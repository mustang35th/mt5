//+------------------------------------------------------------------+
//|                       ZigZagElliotM5ObservationHistoryReader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_HISTORY_READER_MQH
#define MSTNG_M5_OBSERVATION_HISTORY_READER_MQH

#include <Mstng\Database\Dao\JpyPipConversionDao.mqh>
#include <Mstng\Database\Query\M5ObservationIdentity.mqh>
#include <Mstng\Database\Query\M5ObservationReadData.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Database\SqliteDatabase.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * M5観測DBの保存波動を読み取り専用で取得する。
 * Run選択と7足取得は同一読取トランザクションで行い、再分析やDDLを実行しない。
 */
class ZigZagElliotM5ObservationHistoryReader : public M5ObservationDetailSource {
public:
    /**
     * 未接続状態を初期化する。
     */
    ZigZagElliotM5ObservationHistoryReader() {
        this.database = NULL;
        ZeroMemory(this.lastResult);
        this.clearQueryCache();
        this.resetQueryTiming();
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * 所有する読取接続を解放する。
     */
    ~ZigZagElliotM5ObservationHistoryReader() {
        this.close();
    }

    /**
     * 既存のM5観測DBを読み取り専用で開く。
     */
    bool open(const string fromFileName, const bool fromUseCommonFolder, string &fromError) {
        this.close();
        fromError = "";
        if (fromFileName == "") {
            fromError = "M5観測DBファイル名が指定されていません。";

            return false;
        }

        this.database = new SqliteDatabase(fromFileName, fromUseCommonFolder);
        if (this.database == NULL || !this.database.openReadOnly()) {
            fromError = "M5観測DBを読み取り専用で開けません。";
            this.close();

            return false;
        }

        return true;
    }

    /**
     * 選択キャッシュと同じ観測のRun UIDを取得する。変更された観測へ補正を混在させない。
     */
    bool loadCorrectionRunUid(const M5ObservationHistoryRecord &fromRecord,
            const string fromSymbol, string &fromRunUid, const string fromMode) {
        fromRunUid = "";
        if (this.database == NULL || fromRecord.id <= 0 || fromRecord.snapshotHash == "") {
            return false;
        }

        int request = DatabasePrepare(this.database.getHandle(),
            "SELECT r.run_uid FROM zigzag_elliot_observations o JOIN zigzag_elliot_alert_runs r ON r.id=o.run_id "
            "WHERE o.id=? AND o.run_id=? AND o.symbol_name=? AND o.anchor_time_frame=5 "
            "AND o.anchor_bar_time=? AND o.snapshot_hash=? AND o.source_mode=? AND r.source_mode=o.source_mode");
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool success = DatabaseBind(request, 0, fromRecord.id) && DatabaseBind(request, 1, fromRecord.runId)
            && DatabaseBind(request, 2, fromSymbol) && DatabaseBind(request, 3, (long)fromRecord.barTime)
            && DatabaseBind(request, 4, fromRecord.snapshotHash) && DatabaseBind(request, 5, fromMode)
            && DatabaseRead(request) && DatabaseColumnText(request, 0, fromRunUid)
            && fromRunUid != "" && fromRunUid == fromRecord.runUid;
        DatabaseFinalize(request);

        return success;
    }

    /**
     * このReaderが所有する接続だけを閉じる。
     */
    void close() {
        ZeroMemory(this.lastResult);
        this.clearQueryCache();
        if (this.database != NULL) {
            delete this.database;
            this.database = NULL;
        }
    }

    /**
     * 最後に正常取得した半開区間の開始時刻を返す。
     */
    datetime getLastReadStartTime() const {
        return this.lastResult.readStartTime;
    }

    /**
     * 直前の表示範囲変更で重複区間を取得対象から除いた場合true。
     */
    bool hasReusedRange() const { return this.lastResult.reusedRange; }

    /**
     * 同じ読取Snapshot内で確認した観測IDの上限を返す。
     */
    long getLastReadMaxId() const {
        return this.lastResult.maxId;
    }

    /**
     * 直近の取得でRun選択に要したマイクロ秒を返す。
     */
    ulong getRunMicroseconds() const { return this.runMicroseconds; }

    /**
     * 観測SQLの準備・実行・走査・解放時間から保存値の復元時間を除いて返す。
     */
    ulong getSqlMicroseconds() const { return this.sqlMicroseconds; }

    /**
     * 親観測と時間足ごとの保存値の復元・検証に要したマイクロ秒を返す。
     */
    ulong getRestoreMicroseconds() const { return this.restoreMicroseconds; }

    /**
     * 他接続のコミットで変わる更新番号を取得する。同じ接続の値同士でのみ比較する。
     * 取得失敗時は0を返し、利用側はキャッシュを使わず通常読込へ戻す。
     */
    long getDataVersion() {
        if (this.database == NULL || !this.database.isOpen()) {
            return 0;
        }

        return this.readVersion("PRAGMA data_version");
    }

    /**
     * 指定Runを優先し、同じ分析設定の過去Runで欠損時刻を補った半開区間を取得する。
     * Run0は表示範囲によらず既知時刻までに記録がある最新Runを選ぶ。
     * 同一バーの重複、取得列の形式不整合、2000件超過は一部表示せずエラーにする。
     * @param fromMarkersOnly 一覧とホバー用の列に限定し、詳細列の検証を選択時に行う。
     */
    bool selectRecords(
        const string fromSymbol, const string fromSourceMode, const string fromSourceServer,
        const long fromRequestedRunId, const datetime fromStartTime, const datetime fromEndTime,
        const datetime fromKnownTime, long &fromResolvedRunId,
        M5ObservationHistoryRecord &fromRecords[], string &fromError,
        const long fromCachedRunId = 0, const datetime fromIncrementalStart = 0,
        const long fromPreviousMaxId = 0, const bool fromMarkersOnly = false,
        const datetime fromReuseStart = 0, const datetime fromReuseEnd = 0, const long fromReuseVersion = 0
    ) {
        M5ObservationReadRequest request;
        request.symbol = fromSymbol;
        request.mode = fromSourceMode;
        request.server = fromSourceServer;
        request.requestedRunId = fromRequestedRunId;
        request.startTime = fromStartTime;
        request.endTime = fromEndTime;
        request.knownTime = fromKnownTime;
        request.cachedRunId = fromCachedRunId;
        request.incrementalStart = fromIncrementalStart;
        request.previousMaxId = fromPreviousMaxId;
        request.markersOnly = fromMarkersOnly;
        request.reuseRange.startTime = fromReuseStart;
        request.reuseRange.endTime = fromReuseEnd;
        request.reuseVersion = fromReuseVersion;

        M5ObservationReadResult result;
        bool success = this.readRecords(request, result, fromRecords, fromError);
        fromResolvedRunId = result.resolvedRunId;

        return success;
    }

    /**
     * 設定Runの解決と通常観測の取得を同じ読取トランザクションで実行する。
     * 失敗時は今回の取得結果と観測配列を空にする。
     */
    bool readRecords(const M5ObservationReadRequest &fromRequest, M5ObservationReadResult &fromResult,
            M5ObservationHistoryRecord &fromRecords[], string &fromError) {
        this.lastResult.reusedRange = false;
        this.resetQueryTiming();
        ArrayFree(fromRecords);
        ZeroMemory(fromResult);
        fromError = "";
        if (this.database == NULL || !this.database.isOpen()) {
            fromError = "M5観測DBが開かれていません。";

            return false;
        }

        if (fromRequest.symbol == "" || fromRequest.server == ""
                || (fromRequest.mode != "LIVE" && fromRequest.mode != "TESTER")
                || fromRequest.requestedRunId < 0 || fromRequest.startTime < 0
                || fromRequest.endTime <= fromRequest.startTime || fromRequest.knownTime <= 0) {
            fromError = "M5観測の通貨・実行元・Run・日時範囲が不正です。";

            return false;
        }

        ResetLastError();
        if (!DatabaseExecute(this.database.getHandle(), "BEGIN")) {
            this.clearQueryCache();
            this.databaseError("begin snapshot", fromError);

            return false;
        }

        long runId = 0;
        string analysisVersion = "";
        string analysisHash = "";
        datetime readStartTime = fromRequest.startTime;
        bool reuse = false;
        long maxId = 0;
        bool success = this.prepareQueries(fromError);
        if (success) {
            ulong runStarted = GetMicrosecondCount();
            success = this.selectRun(fromRequest.symbol, fromRequest.mode, fromRequest.server,
                fromRequest.requestedRunId, fromRequest.knownTime,
                runId, analysisVersion, analysisHash, fromError);
            this.runMicroseconds = GetMicrosecondCount() - runStarted;
        }

        string signature = this.columnSignature + "|" + analysisVersion + "|" + analysisHash;
        if (success && runId > 0) {
            datetime insertedStart = 0;
            success = this.readInsertedRange(fromRequest.symbol, fromRequest.mode, fromRequest.server,
                fromRequest.startTime, fromRequest.endTime, fromRequest.knownTime,
                fromRequest.previousMaxId, maxId, insertedStart, fromError);
            if (success) {
                readStartTime = this.resolveReadStart(fromRequest.startTime, fromRequest.endTime, fromRequest.incrementalStart,
                    fromRequest.cachedRunId, runId, fromRequest.previousMaxId, maxId, signature, insertedStart);
            }
        }

        if (success && runId > 0) {
            ulong loadStarted = GetMicrosecondCount();
            // 同一の読取トランザクション内で再確認し、更新があれば重複区間も読み直す。
            reuse = fromRequest.markersOnly && fromRequest.incrementalStart == 0
                && fromRequest.reuseRange.startTime >= fromRequest.startTime
                && fromRequest.reuseRange.startTime < fromRequest.reuseRange.endTime
                && fromRequest.reuseRange.endTime <= fromRequest.endTime
                && fromRequest.cachedRunId == runId && signature == this.lastReadSignature
                && fromRequest.previousMaxId > 0 && maxId == fromRequest.previousMaxId
                && fromRequest.reuseVersion > 0 && this.getDataVersion() == fromRequest.reuseVersion;
            if (reuse && fromRequest.startTime < fromRequest.reuseRange.startTime) {
                success = this.loadRecords(fromRequest.symbol, fromRequest.mode, fromRequest.server,
                    runId, fromRequest.startTime, fromRequest.reuseRange.startTime, fromRequest.knownTime,
                    analysisVersion, analysisHash, fromRecords, fromError, true, this.restoreMicroseconds);
            }

            datetime remainingStart = readStartTime;
            if (reuse) {
                remainingStart = fromRequest.reuseRange.endTime;
            }

            if (success && remainingStart < fromRequest.endTime) {
                success = this.loadRecords(fromRequest.symbol, fromRequest.mode, fromRequest.server,
                    runId, remainingStart, fromRequest.endTime, fromRequest.knownTime,
                    analysisVersion, analysisHash, fromRecords, fromError, fromRequest.markersOnly, this.restoreMicroseconds);
            }

            this.sqlMicroseconds = GetMicrosecondCount() - loadStarted - this.restoreMicroseconds;
        }

        if (success) {
            ResetLastError();
            success = DatabaseExecute(this.database.getHandle(), "COMMIT");
            if (!success) {
                this.databaseError("commit snapshot", fromError);
            }
        }
        if (!success) {
            DatabaseExecute(this.database.getHandle(), "ROLLBACK");
            this.clearQueryCache();
            ArrayFree(fromRecords);

            return false;
        }

        fromResult.resolvedRunId = runId;
        fromResult.reusedRange = reuse;
        fromResult.readStartTime = readStartTime;
        fromResult.maxId = maxId;
        this.lastResult = fromResult;
        this.lastReadSignature = signature;
        this.detailRunId = runId;
        this.detailSymbol = fromRequest.symbol;
        this.detailMode = fromRequest.mode;
        this.detailServer = fromRequest.server;
        this.detailKnownTime = fromRequest.knownTime;
        this.detailAnalysisVersion = analysisVersion;
        this.detailAnalysisHash = analysisHash;

        return true;
    }

    /**
     * 一覧と同じRun・既知時刻・分析条件で選択したM5時刻だけを復元する。
     * 差分読込の位置・ID上限・計測値は変更しない。
     */
    bool loadDetail(const M5ObservationHistoryRecord &fromMarker, M5ObservationHistoryRecord &fromDetail) {
        if (this.database == NULL || this.detailRunId <= 0 || fromMarker.id <= 0 || fromMarker.barTime <= 0) {
            return false;
        }

        M5ObservationHistoryRecord records[];
        string error = "";
        ulong elapsed = 0;
        if (!this.loadRecords(this.detailSymbol, this.detailMode, this.detailServer, this.detailRunId,
                fromMarker.barTime, fromMarker.barTime + 1, this.detailKnownTime, this.detailAnalysisVersion,
                this.detailAnalysisHash, records, error, false, elapsed) || ArraySize(records) != 1) {
            return false;
        }

        if (!M5ObservationIdentity::matches(records[0], fromMarker.runId, fromMarker.runUid,
                fromMarker.id, fromMarker.snapshotHash) || records[0].barTime != fromMarker.barTime
                || records[0].jstTime != fromMarker.jstTime || records[0].captureTime != fromMarker.captureTime) {
            return false;
        }

        fromDetail = records[0];
        fromDetail.strength = fromMarker.strength;
        fromDetail.correctionState = fromMarker.correctionState;
        fromDetail.correctionTimeFrame = fromMarker.correctionTimeFrame;

        return true;
    }

private:
    /** 一覧の基準Run。過去Runからの補完もこのRunを基準に再照合する。 */
    long detailRunId;

    /** 一覧取得時の銘柄。 */
    string detailSymbol;

    /** 一覧取得時の実行モード。 */
    string detailMode;

    /** 一覧取得時のサーバー。 */
    string detailServer;

    /** 一覧取得時に参照できた最終時刻。 */
    datetime detailKnownTime;

    /** 一覧取得時の分析バージョン。 */
    string detailAnalysisVersion;

    /** 一覧取得時の分析設定ハッシュ。 */
    string detailAnalysisHash;

    /** SQLの生成時に確認した同一接続のスキーマ番号。0は再利用不可。 */
    long querySchemaVersion;

    /** 検証した4テーブルの列構成を連結した差分判定用の署名。 */
    string columnSignature;

    /** 列構成に対応するRun選択SQL。 */
    string runSql;

    /** 列構成に対応する親観測と7足の取得SQL。 */
    string recordsSql;

    /** 詳細パネル専用の列を除いたマーカー・ホバー用SQL。 */
    string markerSql;

    /** 新規観測の範囲とID上限の取得SQL。 */
    string insertedRangeSql;

    /** 旧DBで任意のRun UID列を判定するための列一覧。 */
    string runColumns;

    /** 既存の取得メソッドから参照する読込結果。 */
    M5ObservationReadResult lastResult;

    /** 列構成・分析設定の変更を検知する署名。 */
    string lastReadSignature;

    /** 読み取り専用接続。 */
    SqliteDatabase *database;

    /** 読取失敗の診断ロガー。 */
    Logger logger;

    /** Run選択の所要時間。 */
    ulong runMicroseconds;

    /** 保存値の復元を除いた観測SQLの所要時間。 */
    ulong sqlMicroseconds;

    /** 親観測・時間足行の復元と検証の累計時間。 */
    ulong restoreMicroseconds;

    /**
     * 同じ接続の更新番号またはスキーマ番号を取得する。取得できない場合は再利用しない。
     */
    long readVersion(const string fromPragma) {
        string error = "";
        int request = this.prepare(fromPragma, error);
        if (request == INVALID_HANDLE) {
            return 0;
        }

        long version = 0;
        bool hasRow = false;
        if (!this.readNext(request, hasRow, error) || !hasRow
                || !this.readLongValue(request, 0, version)) {
            version = 0;
        }

        DatabaseFinalize(request);

        return version;
    }

    /**
     * 接続変更・読込失敗時に、列構成を前提にしたSQLと差分読込の署名を破棄する。
     */
    void clearQueryCache() {
        this.querySchemaVersion = 0;
        this.runColumns = "";
        this.columnSignature = "";
        this.runSql = "";
        this.recordsSql = "";
        this.markerSql = "";
        this.detailRunId = 0;
        this.insertedRangeSql = "";
        this.lastReadSignature = "";
    }

    /**
     * 読取トランザクション内で列構成を確認し、同じスキーマのSQL文字列だけを再利用する。
     * 番号を確認できない場合は従来どおり列を検査し、次の読込でも再検査する。
     */
    bool prepareQueries(string &fromError) {
        long schemaVersion = this.readVersion("PRAGMA main.schema_version");
        if (schemaVersion > 0 && schemaVersion == this.querySchemaVersion) {
            return true;
        }

        this.clearQueryCache();
        string observationColumns = "";
        string frameColumns = "";
        string metricsColumns = "";
        if (!this.inspectColumns(observationColumns, frameColumns, metricsColumns, fromError)) {
            return false;
        }

        this.columnSignature = this.runColumns + "|" + observationColumns + "|" + frameColumns + "|" + metricsColumns;
        this.runSql = this.buildRunSql(metricsColumns, this.hasRunIndex());
        this.recordsSql = this.buildRecordsSql(observationColumns, frameColumns, metricsColumns, false);
        this.markerSql = this.buildRecordsSql(observationColumns, frameColumns, metricsColumns, true);
        this.insertedRangeSql = this.buildInsertedRangeSql();
        this.querySchemaVersion = schemaVersion;

        return true;
    }

    /**
     * 引数不正や読込失敗でも前回の計測値を返さないようにする。
     */
    void resetQueryTiming() {
        this.runMicroseconds = 0;
        this.sqlMicroseconds = 0;
        this.restoreMicroseconds = 0;
    }

    /**
     * Run・列・分析設定・ID上限が連続する時だけ差分を許可し、遅れて追加された時刻も含める。
     */
    datetime resolveReadStart(const datetime fromStart, const datetime fromEnd,
            const datetime fromIncrementalStart, const long fromCachedRunId, const long fromRunId,
            const long fromPreviousMaxId, const long fromMaxId, const string fromSignature,
            const datetime fromInsertedStart) {
        if (fromCachedRunId != fromRunId || fromPreviousMaxId <= 0 || fromMaxId < fromPreviousMaxId
                || fromSignature != this.lastReadSignature
                || fromIncrementalStart <= fromStart || fromIncrementalStart >= fromEnd) {
            return fromStart;
        }

        if (fromInsertedStart > 0 && fromInsertedStart >= fromStart && fromInsertedStart < fromIncrementalStart) {
            return fromInsertedStart;
        }

        return fromIncrementalStart;
    }

    /**
     * ID増分から追加された最古の表示時刻を探す。子行の修正・削除は定期全体照合で検出する。
     */
    string buildInsertedRangeSql() {
        string sql = "SELECT (SELECT COALESCE(MAX(id),0) FROM zigzag_elliot_observations),";
        sql += "COALESCE(MIN(anchor_bar_time),0) FROM zigzag_elliot_observations NOT INDEXED ";
        sql += "WHERE id>?1 AND symbol_name=?2 AND source_mode=?3 AND source_server=?4 ";
        sql += "AND anchor_bar_time>=?5 AND anchor_bar_time<?6 AND anchor_bar_time<=?7";

        return sql;
    }

    /**
     * Run選択・波動取得と同じトランザクションで、新規観測の範囲とID上限を読む。
     */
    bool readInsertedRange(const string fromSymbol, const string fromMode, const string fromServer,
            const datetime fromStart, const datetime fromEnd, const datetime fromKnown,
            const long fromPreviousMaxId, long &fromMaxId, datetime &fromInsertedStart, string &fromError) {
        int request = this.prepare(this.insertedRangeSql, fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        // 全体取得ではMINの検索を省略し、ID上限だけを取得する。
        long previousMaxId = fromPreviousMaxId;
        if (previousMaxId <= 0) {
            previousMaxId = LONG_MAX;
        }

        bool hasRow = false;
        long insertedStart = 0;
        bool success = DatabaseBind(request, 0, previousMaxId)
            && DatabaseBind(request, 1, fromSymbol) && DatabaseBind(request, 2, fromMode)
            && DatabaseBind(request, 3, fromServer) && DatabaseBind(request, 4, (long)fromStart)
            && DatabaseBind(request, 5, (long)fromEnd) && DatabaseBind(request, 6, (long)fromKnown)
            && this.readNext(request, hasRow, fromError) && hasRow
            && this.readLongValue(request, 0, fromMaxId) && this.readLongValue(request, 1, insertedStart);
        DatabaseFinalize(request);
        if (!success) {
            this.databaseError("read inserted range", fromError);

            return false;
        }

        fromInsertedStart = (datetime)insertedStart;

        return true;
    }

    /**
     * 必須列を確認し、旧DBの任意列有無を保持する。
     */
    bool inspectColumns(string &fromObservationColumns, string &fromFrameColumns,
            string &fromMetricsColumns, string &fromError) {
        if (!this.tableColumns("zigzag_elliot_alert_runs", this.runColumns, fromError)
                || !this.tableColumns("zigzag_elliot_observations", fromObservationColumns, fromError)
                || !this.tableColumns("zigzag_elliot_observation_timeframes", fromFrameColumns, fromError)
                || !this.tableColumns("zigzag_elliot_observation_capture_metrics", fromMetricsColumns, fromError)) {
            return false;
        }

        if (!this.hasColumns(this.runColumns,
                "id,schema_version,strategy,strategy_version,source_mode,source_server,analysis_version,analysis_input_hash,analysis_input_text")
                || !this.hasColumns(fromObservationColumns,
                    "id,run_id,source_mode,source_server,symbol_name,anchor_time_frame,anchor_bar_time,capture_phase,analysis_version,analysis_input_hash,time_frame_count")
                || !this.hasColumns(fromFrameColumns,
                    "id,observation_id,time_frame,time_frame_order,is_anchor_time_frame,latest_elliot_label,latest_sub_elliot_index,latest_sub_elliot_label,is_wave_uptrend,is_buy,is_wave_confirmed,latest_point_time,latest_point_rate")
                || (fromMetricsColumns != "," && !this.hasColumns(fromMetricsColumns, "observation_id"))) {
            fromError = "M5観測DBの必須テーブル・列が不足しています。";

            return false;
        }

        return true;
    }

    /**
     * 指定列がすべて存在することを確認する。
     */
    bool hasColumns(const string fromColumns, const string fromRequired) {
        string names[];
        int count = StringSplit(fromRequired, ',', names);
        for (int i = 0; i < count; i++) {
            if (StringFind(fromColumns, "," + names[i] + ",") < 0) {
                return false;
            }
        }

        return true;
    }

    /**
     * 未実装の旧列をSQL NULLへ置き換える。
     */
    string optionalColumn(const string fromColumns, const string fromName, const string fromAlias) {
        if (StringFind(fromColumns, "," + fromName + ",") < 0) {
            return "NULL";
        }

        return fromAlias + fromName;
    }

    /**
     * 品質表の観測ID索引で保存取得時刻を取得する。全表集計は行わない。
     */
    string captureExpression(const string fromMetricsColumns) {
        if (!this.hasColumns(fromMetricsColumns, "observation_id,capture_market_time")) {
            return "NULL";
        }

        return "(SELECT MAX(capture_market_time) FROM zigzag_elliot_observation_capture_metrics "
            + "WHERE observation_id=o.id)";
    }

    /**
     * 同じ観測IDの品質行数を索引で取得し、破損DBの重複を検査できるようにする。
     */
    string metricsCountExpression(const string fromMetricsColumns) {
        if (fromMetricsColumns == ",") {
            return "NULL";
        }

        return "(SELECT COUNT(*) FROM zigzag_elliot_observation_capture_metrics WHERE observation_id=o.id)";
    }

    /**
     * スキーマの確認時だけ、保存側のRun索引が全行を対象にrun_idで始まるか調べる。
     * 旧DBや索引情報を取得できない環境では、索引を指定せずに検索する。
     */
    bool hasRunIndex() {
        int request = DatabasePrepare(this.database.getHandle(),
            "SELECT 1 FROM pragma_index_list('zigzag_elliot_observations') i "
            "JOIN pragma_index_info(i.name) c ON c.seqno=0 AND c.name='run_id' "
            "WHERE i.name='idx_zigzag_elliot_observations_run_id' AND i.partial=0 LIMIT 1");
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool found = DatabaseRead(request);
        DatabaseFinalize(request);

        return found;
    }

    /**
     * 表示範囲とは独立した互換Runの選択SQLを生成する。
     * 候補Runごとの存在確認では、同一銘柄の全期間を繰り返し走査しないようにする。
     */
    string buildRunSql(const string fromMetricsColumns, const bool fromUseRunIndex) {
        string capture = this.captureExpression(fromMetricsColumns);
        string sql = "SELECT r.id,r.analysis_version,r.analysis_input_hash FROM zigzag_elliot_alert_runs r ";
        sql += "WHERE r.source_mode=?2 AND r.source_server=?3 AND (?4=0 OR r.id=?4) ";
        sql += "AND r.schema_version=1 AND r.strategy='M5_OBSERVATION_ALL' ";
        sql += "AND r.strategy_version='M5_OBSERVATION_ALL_V1' ";
        sql += "AND substr(r.analysis_input_text,1,26)='M5_OBSERVATION_PROFILE_V1|' ";
        sql += "AND r.analysis_version<>'' AND r.analysis_input_hash<>'' ";
        sql += "AND EXISTS (SELECT 1 FROM zigzag_elliot_observations o ";
        if (fromUseRunIndex) {
            sql += "INDEXED BY idx_zigzag_elliot_observations_run_id ";
        }

        sql += "WHERE o.run_id=r.id ";
        sql += "AND o.symbol_name=?1 AND o.source_mode=r.source_mode AND o.source_server=r.source_server ";
        sql += "AND o.anchor_time_frame=5 AND o.anchor_bar_time>0 AND o.anchor_bar_time<=?5 ";
        sql += "AND (" + capture + " IS NULL OR " + capture + "<=?5)) ";
        sql += "ORDER BY r.id DESC LIMIT 1";

        return sql;
    }

    /**
     * 同じ設定の対象Run以前からM5時刻ごとに最新Runを選び、保存7足を一括取得する。
     * 同じRun・時刻の重複は残して検査し、2001件目で表示上限超過を検出する。
     */
    string buildRecordsSql(const string fromObservationColumns, const string fromFrameColumns,
            const string fromMetricsColumns, const bool fromMarkersOnly) {
        string capture = this.captureExpression(fromMetricsColumns);
        string sql = "WITH compatible_runs AS (SELECT r.id," + this.optionalColumn(this.runColumns, "run_uid", "r.")
            + " AS original_run_uid FROM zigzag_elliot_alert_runs r ";
        sql += "JOIN zigzag_elliot_alert_runs target ON target.id=?1 ";
        sql += "WHERE r.id<=target.id AND r.source_mode=?3 AND r.source_server=?4 ";
        sql += "AND r.schema_version=target.schema_version AND r.strategy=target.strategy ";
        sql += "AND r.strategy_version=target.strategy_version AND r.analysis_version=target.analysis_version ";
        sql += "AND r.analysis_input_hash=target.analysis_input_hash ";
        sql += "AND r.analysis_input_text=target.analysis_input_text), ";

        // 時刻ごとの最大Runを候補行に付け、同一Runの重複は検査用に残す。
        sql += "candidates AS (SELECT o.id,o.run_id,o.anchor_bar_time,r.original_run_uid,";
        sql += "MAX(o.run_id) OVER (PARTITION BY o.anchor_bar_time) AS preferred_run_id,";
        sql += capture + " AS recorded_capture_time,";
        sql += this.metricsCountExpression(fromMetricsColumns) + " AS recorded_metric_count ";
        sql += "FROM zigzag_elliot_observations o JOIN compatible_runs r ON r.id=o.run_id ";
        sql += "WHERE o.symbol_name=?2 AND o.source_mode=?3 AND o.source_server=?4 ";
        sql += "AND o.anchor_bar_time>=?5 AND o.anchor_bar_time<?6 AND o.anchor_bar_time<=?7 ";
        // 既知時刻は正の値。取得時刻が未記録の行も従来どおり候補に含める。
        sql += "AND COALESCE(" + capture + ",0)<=?7), ";
        sql += "selected AS (SELECT * FROM candidates WHERE run_id=preferred_run_id ";
        sql += "ORDER BY anchor_bar_time,id LIMIT 2001) ";

        // 件数を制限してから親観測の詳細と時間足を取得する。
        sql += "SELECT o.id,o.run_id,o.anchor_bar_time,";
        sql += this.optionalColumn(fromObservationColumns, "anchor_jst_time", "o.");
        sql += ",s.recorded_capture_time,s.recorded_metric_count,f.id,f.time_frame,f.time_frame_order,";
        sql += "f.latest_elliot_label,f.latest_sub_elliot_index,f.latest_sub_elliot_label,";
        sql += this.optionalColumn(fromFrameColumns, "latest_point_org_elliot_label", "f.");
        sql += ",f.is_wave_uptrend,f.is_buy,f.is_wave_confirmed,";
        sql += this.optionalColumn(fromFrameColumns, "latest_point_is_added", "f.");
        sql += ",f.latest_point_time,f.latest_point_rate,o.anchor_time_frame,o.capture_phase,";
        sql += "o.time_frame_count,o.analysis_version,o.analysis_input_hash,f.is_anchor_time_frame";
        if (!fromMarkersOnly) {
            sql += "," + this.optionalColumn(fromFrameColumns, "is_ema200_buy", "f.") + ",";
            sql += this.optionalColumn(fromFrameColumns, "is_ema200_sell", "f.") + ",";
            sql += this.optionalColumn(fromFrameColumns, "is_price_movement_valid", "f.") + ",";
            sql += this.optionalColumn(fromFrameColumns, "price_movement_level", "f.") + ",";
            sql += this.optionalColumn(fromFrameColumns, "price_movement_activity_ratio", "f.") + ",";
            sql += this.optionalColumn(fromFrameColumns, "latest_point_org_elliot_index", "f.") + ",";
            sql += this.optionalColumn(fromFrameColumns, "previous_motive_sub_elliot_index", "f.") + ",";
            sql += this.optionalColumn(fromFrameColumns, "latest_point_pips_diff", "f.") + ",";
            sql += this.optionalColumn(fromFrameColumns, "latest_point_fibonacci_percent", "f.") + ",";
            sql += this.optionalColumn(fromFrameColumns, "latest_point_fibonacci_expansion_percent", "f.") + ",";
            sql += this.optionalColumn(fromFrameColumns, "latest_point_jst_time", "f.") + ",";
            sql += this.optionalColumn(fromFrameColumns, "gmma_trend_count", "f.") + ",";
            sql += this.optionalColumn(fromFrameColumns, "gmma_cross_count", "f.");
            sql += "," + JpyPipConversionDao::projection(fromObservationColumns, "o.");
            sql += "," + this.optionalColumn(fromFrameColumns, "parent_info_status", "f.");
            sql += "," + this.optionalColumn(fromFrameColumns, "parent_wave_index", "f.");
            sql += "," + this.optionalColumn(fromFrameColumns, "parent_wave_label", "f.");
            sql += "," + this.optionalColumn(fromFrameColumns, "parent_is_uptrend", "f.");
            sql += "," + this.optionalColumn(fromFrameColumns, "parent_pips_diff", "f.");
            sql += "," + this.optionalColumn(fromFrameColumns, "parent_ratio_status", "f.");
            sql += "," + this.optionalColumn(fromFrameColumns, "parent_ratio_type", "f.");
            sql += "," + this.optionalColumn(fromFrameColumns, "parent_ratio", "f.");
            sql += "," + this.optionalColumn(fromFrameColumns, "parent_start_time", "f.");
            sql += "," + this.optionalColumn(fromFrameColumns, "parent_end_time", "f.");
            sql += "," + this.optionalColumn(fromFrameColumns, "parent_start_rate", "f.");
            sql += "," + this.optionalColumn(fromFrameColumns, "parent_end_rate", "f.");
        }

        sql += "," + this.optionalColumn(fromObservationColumns, "snapshot_hash", "o.");
        sql += ",s.original_run_uid";
        sql += " FROM selected s JOIN zigzag_elliot_observations o ON o.id=s.id ";
        sql += "LEFT JOIN zigzag_elliot_observation_timeframes f ON f.observation_id=o.id ";
        // 子行はreadFrameでtime_frame_orderの位置に格納するため、親観測の順序だけを指定する。
        sql += "ORDER BY s.anchor_bar_time,s.id";

        return sql;
    }

    /**
     * 最新の互換Runを一つ選ぶ。明示したRunが一致しない場合は他Runへ切り替えない。
     */
    bool selectRun(const string fromSymbol, const string fromSourceMode, const string fromSourceServer,
            const long fromRequestedRunId, const datetime fromKnownTime,
            long &fromRunId, string &fromAnalysisVersion, string &fromAnalysisHash, string &fromError) {
        int request = this.prepare(this.runSql, fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool success = DatabaseBind(request, 0, fromSymbol)
            && DatabaseBind(request, 1, fromSourceMode) && DatabaseBind(request, 2, fromSourceServer)
            && DatabaseBind(request, 3, fromRequestedRunId) && DatabaseBind(request, 4, (long)fromKnownTime);
        if (!success) {
            this.databaseError("bind run", fromError);
        }

        bool hasRow = false;
        if (success) {
            success = this.readNext(request, hasRow, fromError);
        }
        if (success && hasRow) {
            success = this.readLongValue(request, 0, fromRunId) && fromRunId > 0
                && this.readTextValue(request, 1, fromAnalysisVersion) && fromAnalysisVersion != ""
                && this.readTextValue(request, 2, fromAnalysisHash) && fromAnalysisHash != "";
            if (!success) {
                fromError = "M5観測Runの識別情報が不正です。";
            }
        } else if (success && fromRequestedRunId > 0) {
            fromError = "指定Runに一致するM5観測がありません。通貨・実行元・形式を確認してください。";
            success = false;
        }

        DatabaseFinalize(request);

        return success;
    }

    /**
     * 対象Runと互換の過去Runから、時刻ごとの親観測と子7足を一つの要求で取得する。
     */
    bool loadRecords(const string fromSymbol, const string fromSourceMode, const string fromSourceServer,
            const long fromRunId, const datetime fromStartTime, const datetime fromEndTime,
            const datetime fromKnownTime, const string fromAnalysisVersion, const string fromAnalysisHash,
            M5ObservationHistoryRecord &fromRecords[], string &fromError,
            const bool fromMarkersOnly, ulong &fromRestoreMicroseconds) {
        int request = INVALID_HANDLE;
        if (fromMarkersOnly) {
            request = this.prepare(this.markerSql, fromError);
        } else {
            request = this.prepare(this.recordsSql, fromError);
        }

        if (request == INVALID_HANDLE) {
            return false;
        }

        bool success = DatabaseBind(request, 0, fromRunId) && DatabaseBind(request, 1, fromSymbol)
            && DatabaseBind(request, 2, fromSourceMode) && DatabaseBind(request, 3, fromSourceServer)
            && DatabaseBind(request, 4, (long)fromStartTime) && DatabaseBind(request, 5, (long)fromEndTime)
            && DatabaseBind(request, 6, (long)fromKnownTime);
        if (!success) {
            this.databaseError("bind observations", fromError);
        }

        bool hasRow = false;
        while (success) {
            if (!this.readNext(request, hasRow, fromError)) {
                success = false;
                break;
            }
            if (!hasRow) {
                break;
            }

            ulong restoreStarted = GetMicrosecondCount();
            success = this.appendRow(request, fromRunId, fromKnownTime,
                fromAnalysisVersion, fromAnalysisHash, fromRecords, fromError, fromMarkersOnly);
            fromRestoreMicroseconds += GetMicrosecondCount() - restoreStarted;
        }

        DatabaseFinalize(request);

        return success;
    }

    /**
     * 親観測の切替時に上限・重複・保存メタデータを検証して7足を格納する。
     */
    bool appendRow(const int fromRequest, const long fromRunId, const datetime fromKnownTime,
            const string fromAnalysisVersion, const string fromAnalysisHash,
            M5ObservationHistoryRecord &fromRecords[], string &fromError, const bool fromMarkersOnly) {
        long observationId = 0;
        if (!this.readLongValue(fromRequest, 0, observationId) || observationId <= 0) {
            fromError = "M5観測IDが不正です。";

            return false;
        }

        int count = ArraySize(fromRecords);
        if (count == 0 || fromRecords[count - 1].id != observationId) {
            if (count >= M5_OBSERVATION_MAX_SLOTS) {
                fromError = "表示範囲のM5観測が" + IntegerToString(M5_OBSERVATION_MAX_SLOTS)
                    + "件を超えています。チャート表示範囲を狭めてください。";

                return false;
            }

            // 直近2件の差分読込は小さく確保し、全範囲の復元では256件ずつ領域を追加する。
            int reserve = 1;
            if (count >= 2) {
                reserve = MathMin(255, M5_OBSERVATION_MAX_SLOTS - count - 1);
            }

            if (ArrayResize(fromRecords, count + 1, reserve) != count + 1) {
                fromError = "M5観測表示のメモリを確保できません。";

                return false;
            }

            fromRecords[count].clear();
            if (!this.readParent(fromRequest, fromRunId, fromKnownTime,
                    fromAnalysisVersion, fromAnalysisHash, fromRecords[count], fromError, fromMarkersOnly)) {
                return false;
            }

            if (count > 0 && fromRecords[count - 1].barTime == fromRecords[count].barTime) {
                fromError = "同じRun・M5時刻の観測が重複しています。";

                return false;
            }

            count++;
        }

        if (DatabaseColumnType(fromRequest, 6) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        return this.readFrame(fromRequest, fromRecords[count - 1], fromError, fromMarkersOnly);
    }

    /**
     * 親観測の時刻とRunに対する整合を確認する。
     */
    bool readParent(const int fromRequest, const long fromRunId, const datetime fromKnownTime,
            const string fromAnalysisVersion, const string fromAnalysisHash,
            M5ObservationHistoryRecord &fromRecord, string &fromError, const bool fromMarkersOnly) {
        long anchorTimeFrame = 0;
        long timeFrameCount = 0;
        long metricsCount = 0;
        string capturePhase = "";
        string analysisVersion = "";
        string analysisHash = "";
        if (!this.readLongValue(fromRequest, 0, fromRecord.id)
                || !this.readLongValue(fromRequest, 1, fromRecord.runId)
                || fromRecord.runId <= 0 || fromRecord.runId > fromRunId
                || !this.readTimeValue(fromRequest, 2, fromRecord.barTime) || fromRecord.barTime <= 0
                || fromRecord.barTime > fromKnownTime
                || !this.readOptionalTime(fromRequest, 3, fromRecord.jstTime)
                || !this.readOptionalTime(fromRequest, 4, fromRecord.captureTime)
                || fromRecord.captureTime > fromKnownTime
                || !this.readLongValue(fromRequest, 19, anchorTimeFrame) || anchorTimeFrame != PERIOD_M5
                || !this.readTextValue(fromRequest, 20, capturePhase) || capturePhase != "BAR_OPEN_FIRST_SUCCESS"
                || !this.readLongValue(fromRequest, 21, timeFrameCount) || timeFrameCount != 7
                || !this.readTextValue(fromRequest, 22, analysisVersion) || analysisVersion != fromAnalysisVersion
                || !this.readTextValue(fromRequest, 23, analysisHash) || analysisHash != fromAnalysisHash) {
            fromError = "M5観測の保存時刻・Run・分析情報が不正です。";

            return false;
        }

        if (DatabaseColumnType(fromRequest, 5) != DATABASE_FIELD_TYPE_NULL
                && (!this.readLongValue(fromRequest, 5, metricsCount) || metricsCount < 0 || metricsCount > 1)) {
            fromError = "M5観測の取得品質行が重複または不正です。";

            return false;
        }

        if (fromRecord.captureTime > 0 && fromRecord.captureTime < fromRecord.barTime) {
            fromError = "M5観測の取得時刻が基準足より前です。";

            return false;
        }

        // 末尾2列の照合キーは詳細31列を省いた一覧でも取得する。
        int hashColumn = 56;
        if (fromMarkersOnly) {
            hashColumn = 25;
        }

        if (DatabaseColumnType(fromRequest, hashColumn) != DATABASE_FIELD_TYPE_NULL
                && !this.readTextValue(fromRequest, hashColumn, fromRecord.snapshotHash)) {
            fromError = "M5観測の保存ハッシュを取得できません。";

            return false;
        }

        if (DatabaseColumnType(fromRequest, hashColumn + 1) != DATABASE_FIELD_TYPE_NULL
                && !this.readTextValue(fromRequest, hashColumn + 1, fromRecord.runUid)) {
            fromError = "M5観測のRun UIDを取得できません。";

            return false;
        }

        fromRecord.isPreviousRun = fromRecord.runId < fromRunId;
        if (!fromMarkersOnly) {
            JpyPipConversionDao::read(fromRequest, 38, fromRecord.jpyConversion);
        }

        return true;
    }

    /**
     * 保存された時間足と順序を検証し、欠損と重複を区別する。
     */
    bool readFrame(const int fromRequest, M5ObservationHistoryRecord &fromRecord, string &fromError,
            const bool fromMarkersOnly) {
        long frameId = 0;
        long timeFrame = 0;
        long order = 0;
        long anchorFlag = 0;
        if (!this.readLongValue(fromRequest, 6, frameId) || frameId <= 0
                || !this.readLongValue(fromRequest, 7, timeFrame)
                || !this.readLongValue(fromRequest, 8, order) || order < 0 || order > 6
                || fromRecord.frames[(int)order].timeFrame != timeFrame
                || fromRecord.frames[(int)order].hasData
                || !this.readLongValue(fromRequest, 24, anchorFlag)
                || (order == 6 && anchorFlag != 1) || (order != 6 && anchorFlag != 0)) {
            fromError = "M5観測の時間足行が重複または不正です。";

            return false;
        }

        return this.restoreFrame(fromRequest, fromRecord.frames[(int)order], fromError, fromMarkersOnly);
    }

    /**
     * 親観測で初期化した時間足へ直接復元し、取得対象の検証後に取得済みとする。
     */
    bool restoreFrame(const int fromRequest, M5ObservationHistoryFrame &frame, string &fromError,
            const bool fromMarkersOnly) {
        long subIndex = 0;
        if (!this.readTextValue(fromRequest, 9, frame.mainWave) || frame.mainWave == ""
                || !this.readLongValue(fromRequest, 10, subIndex) || subIndex < 0
                || !this.readTextValue(fromRequest, 11, frame.subWave)
                || !this.readFlag(fromRequest, 13, frame.isUptrend)
                || !this.readFlag(fromRequest, 14, frame.isBuy)
                || !this.readFlag(fromRequest, 15, frame.isConfirmed)
                || !this.readTimeValue(fromRequest, 17, frame.pointTime) || frame.pointTime <= 0) {
            fromError = "M5観測の波動ラベル・方向・確定状態が不正です。";

            return false;
        }

        if (subIndex == 0) {
            frame.subWave = "";
        } else if (frame.subWave == "") {
            fromError = "M5観測の副次波ラベルが不足しています。";

            return false;
        }
        if (DatabaseColumnType(fromRequest, 12) != DATABASE_FIELD_TYPE_NULL
                && !this.readTextValue(fromRequest, 12, frame.originalWave)) {
            fromError = "M5観測の元主波ラベルが不正です。";

            return false;
        }

        if (DatabaseColumnType(fromRequest, 16) != DATABASE_FIELD_TYPE_NULL
                && !this.readFlag(fromRequest, 16, frame.isAdded)) {
            fromError = "M5観測の補完ポイント状態が不正です。";

            return false;
        }

        if (DatabaseColumnType(fromRequest, 18) != DATABASE_FIELD_TYPE_NULL) {
            if (!this.readDoubleValue(fromRequest, 18, frame.pointRate) || frame.pointRate <= 0.0) {
                fromError = "M5観測のポイント価格が不正です。";

                return false;
            }

            frame.hasPointRate = true;
        }

        if (!fromMarkersOnly && !this.readFrameDetails(fromRequest, frame, fromError)) {
            return false;
        }

        if (!fromMarkersOnly && !this.readParentWave(fromRequest, frame)) {
            fromError = "M5観測の親波区間・比率が不正です。";

            return false;
        }

        frame.hasData = true;

        return true;
    }

    /**
     * 表形式の詳細表示に使う任意列を取得し、旧DBの欠損を未記録のまま保持する。
     */
    bool readFrameDetails(const int fromRequest, M5ObservationHistoryFrame &fromFrame,
            string &fromError) {
        if (!this.readOptionalFlag(fromRequest, 25, fromFrame.isEma200Buy)
                || !this.readOptionalFlag(fromRequest, 26, fromFrame.isEma200Sell)) {
            fromError = "M5観測のEMA200方向が不正です。";

            return false;
        }

        if (!this.readOptionalFlag(fromRequest, 27, fromFrame.isPriceMovementValid)
                || !this.readOptionalInteger(fromRequest, 28, 3, fromFrame.priceMovementLevel)
                || !this.readOptionalDouble(fromRequest, 29, fromFrame.priceMovementActivityRatio,
                    fromFrame.hasPriceMovementActivityRatio)
                || (fromFrame.hasPriceMovementActivityRatio && fromFrame.priceMovementActivityRatio < 0.0)) {
            fromError = "M5観測の値動き判定が不正です。";

            return false;
        }

        if (!this.readOptionalInteger(fromRequest, 30, INT_MAX, fromFrame.originalWaveIndex)
                || !this.readOptionalInteger(fromRequest, 31, 3, fromFrame.previousMotiveSubElliotIndex)
                || fromFrame.previousMotiveSubElliotIndex == 2
                || !this.readOptionalDouble(fromRequest, 32, fromFrame.pointPipsDiff, fromFrame.hasPointPipsDiff)
                || !this.readOptionalDouble(fromRequest, 33, fromFrame.pointFibonacciPercent,
                    fromFrame.hasPointFibonacciPercent)
                || !this.readOptionalDouble(fromRequest, 34, fromFrame.pointFibonacciExpansionPercent,
                    fromFrame.hasPointFibonacciExpansionPercent)
                || !this.readOptionalTime(fromRequest, 35, fromFrame.pointJstTime)) {
            fromError = "M5観測の元波動・値幅・フィボナッチ・日本時刻が不正です。";

            return false;
        }

        if (!this.readOptionalSignedInteger(fromRequest, 36, fromFrame.gmmaTrendCount,
                fromFrame.hasGmmaTrendCount)
                || !this.readOptionalSignedInteger(fromRequest, 37, fromFrame.gmmaCrossCount,
                    fromFrame.hasGmmaCrossCount)) {
            fromError = "M5観測のGMMA継続数が不正です。";

            return false;
        }

        return true;
    }

    /**
     * 任意の親波12列を保存値のまま読む。旧DB・旧行のNULLを現在値で補完しない。
     */
    bool readParentWave(const int fromRequest, M5ObservationHistoryFrame &fromFrame) {
        fromFrame.parentInfoStatus = "";
        fromFrame.hasParentWave = false;
        fromFrame.hasParentRatio = false;
        fromFrame.parentWaveIndex = -1;
        fromFrame.parentWaveLabel = "";
        fromFrame.parentIsUptrend = -1;
        fromFrame.parentPipsDiff = 0.0;
        fromFrame.parentRatio = 0.0;
        fromFrame.parentStartTime = 0;
        fromFrame.parentEndTime = 0;
        fromFrame.parentStartRate = 0.0;
        fromFrame.parentEndRate = 0.0;
        if (DatabaseColumnType(fromRequest, 44) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        if (!this.readTextValue(fromRequest, 44, fromFrame.parentInfoStatus)) {
            return false;
        }

        if (fromFrame.parentInfoStatus == "NOT_APPLICABLE" || fromFrame.parentInfoStatus == "UNAVAILABLE") {
            return true;
        }

        long waveIndex = 0;
        long direction = -1;
        string ratioStatus = "";
        if (fromFrame.parentInfoStatus != "AVAILABLE"
                || !this.readLongValue(fromRequest, 45, waveIndex) || waveIndex < 1 || waveIndex > INT_MAX
                || !this.readTextValue(fromRequest, 46, fromFrame.parentWaveLabel) || fromFrame.parentWaveLabel == ""
                || !this.readLongValue(fromRequest, 47, direction) || direction < -1 || direction > 1
                || !this.readDoubleValue(fromRequest, 48, fromFrame.parentPipsDiff) || fromFrame.parentPipsDiff < 0.0
                || !this.readTextValue(fromRequest, 49, ratioStatus)
                || !this.readTimeValue(fromRequest, 52, fromFrame.parentStartTime) || fromFrame.parentStartTime <= 0
                || !this.readTimeValue(fromRequest, 53, fromFrame.parentEndTime)
                || fromFrame.parentEndTime <= fromFrame.parentStartTime
                || !this.readDoubleValue(fromRequest, 54, fromFrame.parentStartRate) || fromFrame.parentStartRate <= 0.0
                || !this.readDoubleValue(fromRequest, 55, fromFrame.parentEndRate) || fromFrame.parentEndRate <= 0.0) {
            return false;
        }

        fromFrame.parentWaveIndex = (int)waveIndex;
        fromFrame.parentIsUptrend = (int)direction;
        if (waveIndex == 1) {
            if (ratioStatus != "NOT_APPLICABLE") {
                return false;
            }
        } else {
            string ratioType = "";
            string expectedType = "FE";
            if (waveIndex % 2 == 0) {
                expectedType = "F";
            }

            if (!this.readTextValue(fromRequest, 50, ratioType) || ratioType != expectedType
                    || (ratioStatus != "AVAILABLE" && ratioStatus != "UNAVAILABLE")) {
                return false;
            }

            if (ratioStatus == "AVAILABLE") {
                if (!this.readDoubleValue(fromRequest, 51, fromFrame.parentRatio) || fromFrame.parentRatio < 0.0) {
                    return false;
                }

                fromFrame.hasParentRatio = true;
            }
        }

        fromFrame.hasParentWave = true;

        return true;
    }

    /**
     * 内部エラーをログへ記録し、画面へ短い理由を返す。
     */
    void databaseError(const string fromOperation, string &fromError) {
        int errorCode = GetLastError();
        this.logger.error(__FUNCTION__, StringFormat("M5 observation history read failed. operation=%s error=%d", fromOperation, errorCode));
        fromError = "M5観測DBの読み取りに失敗しました。";
    }

    /**
     * 固定SQLを準備する。
     */
    int prepare(const string fromSql, string &fromError) {
        ResetLastError();
        int request = DatabasePrepare(this.database.getHandle(), fromSql);
        if (request == INVALID_HANDLE) {
            this.databaseError("prepare", fromError);
        }

        return request;
    }

    /**
     * 行終端とDB読取失敗を区別する。
     */
    bool readNext(const int fromRequest, bool &fromHasRow, string &fromError) {
        ResetLastError();
        fromHasRow = DatabaseRead(fromRequest);
        if (fromHasRow) {
            return true;
        }

        if (GetLastError() == ERR_DATABASE_NO_MORE_DATA) {
            return true;
        }

        this.databaseError("read next", fromError);

        return false;
    }

    /**
     * SQLite INTEGERを型変換せず取得する。
     */
    bool readLongValue(const int fromRequest, const int fromColumn, long &fromValue) {
        return DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_INTEGER
            && DatabaseColumnLong(fromRequest, fromColumn, fromValue);
    }

    /**
     * 保存フラグの0・1だけを許可する。
     */
    bool readFlag(const int fromRequest, const int fromColumn, int &fromValue) {
        long value = 0;
        if (!this.readLongValue(fromRequest, fromColumn, value) || (value != 0 && value != 1)) {
            return false;
        }

        fromValue = (int)value;

        return true;
    }

    /**
     * 未記録フラグを-1とし、記録がある場合は0・1だけを取得する。
     */
    bool readOptionalFlag(const int fromRequest, const int fromColumn, int &fromValue) {
        fromValue = -1;
        if (DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        return this.readFlag(fromRequest, fromColumn, fromValue);
    }

    /**
     * 未記録番号を-1とし、記録がある場合は型変換せず非負の整数を取得する。
     */
    bool readOptionalInteger(const int fromRequest, const int fromColumn, const int fromMaximum,
            int &fromValue) {
        fromValue = -1;
        if (DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        long value = 0;
        if (!this.readLongValue(fromRequest, fromColumn, value) || value < 0 || value > fromMaximum) {
            return false;
        }

        fromValue = (int)value;

        return true;
    }

    /**
     * 任意の符号付き整数の有無を分離し、未記録と保存済みのゼロ・負数を区別する。
     */
    bool readOptionalSignedInteger(const int fromRequest, const int fromColumn, int &fromValue,
            bool &fromHasValue) {
        fromValue = 0;
        fromHasValue = false;
        if (DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        long value = 0;
        if (!this.readLongValue(fromRequest, fromColumn, value) || value < INT_MIN || value > INT_MAX) {
            return false;
        }

        fromValue = (int)value;
        fromHasValue = true;

        return true;
    }

    /**
     * 保存された非負の日時を取得する。
     */
    bool readTimeValue(const int fromRequest, const int fromColumn, datetime &fromValue) {
        long value = 0;
        if (!this.readLongValue(fromRequest, fromColumn, value) || value < 0) {
            return false;
        }

        fromValue = (datetime)value;

        return true;
    }

    /**
     * 未記録日時を0のまま残す。
     */
    bool readOptionalTime(const int fromRequest, const int fromColumn, datetime &fromValue) {
        fromValue = 0;
        if (DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        return this.readTimeValue(fromRequest, fromColumn, fromValue);
    }

    /**
     * 保存された有限数だけを取得する。
     */
    bool readDoubleValue(const int fromRequest, const int fromColumn, double &fromValue) {
        ENUM_DATABASE_FIELD_TYPE fieldType = DatabaseColumnType(fromRequest, fromColumn);

        return (fieldType == DATABASE_FIELD_TYPE_INTEGER || fieldType == DATABASE_FIELD_TYPE_FLOAT)
            && DatabaseColumnDouble(fromRequest, fromColumn, fromValue) && MathIsValidNumber(fromValue);
    }

    /**
     * 任意数値の有無を分離し、未記録と保存済みのゼロを区別する。
     */
    bool readOptionalDouble(const int fromRequest, const int fromColumn, double &fromValue,
            bool &fromHasValue) {
        fromValue = 0.0;
        fromHasValue = false;
        if (DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_NULL) {
            return true;
        }

        if (!this.readDoubleValue(fromRequest, fromColumn, fromValue)) {
            return false;
        }

        fromHasValue = true;

        return true;
    }

    /**
     * SQLite TEXTを型変換せず取得する。
     */
    bool readTextValue(const int fromRequest, const int fromColumn, string &fromValue) {
        return DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_TEXT
            && DatabaseColumnText(fromRequest, fromColumn, fromValue);
    }

    /**
     * 固定テーブル名の列一覧を読み取る。存在しない場合はカンマだけを返す。
     */
    bool tableColumns(const string fromTable, string &fromColumns, string &fromError) {
        fromColumns = ",";
        int request = this.prepare("PRAGMA table_info(" + fromTable + ")", fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool success = true;
        bool hasRow = false;
        while (true) {
            if (!this.readNext(request, hasRow, fromError)) {
                success = false;
                break;
            }
            if (!hasRow) {
                break;
            }

            string name = "";
            if (!this.readTextValue(request, 1, name)) {
                fromError = "M5観測DBの列情報が不正です。";
                success = false;
                break;
            }

            fromColumns += name + ",";
        }

        DatabaseFinalize(request);

        return success;
    }
};

#endif // MSTNG_M5_OBSERVATION_HISTORY_READER_MQH
