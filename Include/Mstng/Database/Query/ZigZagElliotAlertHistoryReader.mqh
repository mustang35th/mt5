//+------------------------------------------------------------------+
//|                               ZigZagElliotAlertHistoryReader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_QUERY_ZIGZAG_ELLIOT_ALERT_HISTORY_READER_MQH
#define MSTNG_DATABASE_QUERY_ZIGZAG_ELLIOT_ALERT_HISTORY_READER_MQH

#include <Mstng\Common\AlertDisplayTiming.mqh>
#include <Mstng\Database\Core\SqliteColumnReader.mqh>
#include <Mstng\Database\Dao\H1RangeWarningDao.mqh>
#include <Mstng\Database\Dao\JpyPipConversionDao.mqh>
#include <Mstng\Database\Mapper\Alert\ZigZagElliotAlertCorrectionMapper.mqh>
#include <Mstng\Database\Mapper\Alert\ZigZagElliotAlertMapper.mqh>
#include <Mstng\Database\Mapper\Alert\ZigZagElliotAlertPointMapper.mqh>
#include <Mstng\Database\Mapper\Alert\ZigZagElliotAlertRunMapper.mqh>
#include <Mstng\Database\Mapper\Alert\ZigZagElliotAlertTimeFrameMapper.mqh>
#include <Mstng\Database\Query\AlertAnalysisValidator.mqh>
#include <Mstng\Database\Query\AlertCorrectionValidator.mqh>
#include <Mstng\Database\Query\AlertMarkerMapper.mqh>
#include <Mstng\Database\Query\AlertMarkerSqlBuilder.mqh>
#include <Mstng\Database\SqliteDatabase.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryText.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * アラートマーカーの抽出条件と前回の差分読込位置。
 */
struct AlertMarkerReadRequest {
    /** 銘柄。 */
    string symbol;

    /** 検索対象のRun。0は未指定。 */
    long runId;

    /** 表示期間の開始時刻。 */
    datetime startTime;

    /** 表示期間の終了時刻。 */
    datetime endTime;

    /** エントリーに限定する場合true。 */
    bool entryOnly;

    /** 保存元の実行モード。 */
    string sourceMode;

    /** 保存元のサーバー名。 */
    string sourceServer;

    /** 今回の参照可能時刻。 */
    datetime knownTime;

    /** 表示時間足。 */
    ENUM_TIMEFRAMES timeFrame;

    /** 全Runを対象とする場合true。 */
    bool allRuns;

    /** 差分読込の開始候補。0は全体照合。 */
    datetime refreshTime;

    /** 前回の参照可能時刻。 */
    datetime previousKnownTime;

    /** 前回取得した最大ID。 */
    long previousMaxId;

    /** 前回取得したスキーマバージョン。 */
    long previousSchemaVersion;
};

/**
 * 同一の読取トランザクションで取得したマーカーの読込結果。
 */
struct AlertMarkerReadResult {
    /** 採用したRun。 */
    long resolvedRunId;

    /** 実際の読込開始時刻。0は全体照合。 */
    datetime readStart;

    /** 取得した最大ID。 */
    long maxId;

    /** 読込時のスキーマバージョン。 */
    long schemaVersion;

    /** 保存済み配列に追加・置換・削除がないと確認した場合true。 */
    bool markersUnchanged;

    /** 読込に失敗した場合のエラー内容。 */
    string error;
};

/**
 * M1・M5・M15・H1の保存済み分析とアラートラベルを読み取り専用で取得する。
 * 元分析と補正分析は同じ読取トランザクションで検証する。
 */
class ZigZagElliotAlertHistoryReader {
public:
    /**
     * 未接続状態を初期化する。
     */
    ZigZagElliotAlertHistoryReader() {
        this.database = NULL;
        this.clearAlertColumnCache();
        this.logger.setLevel(LOG_INFO);
    }

    /**
     * 読取接続を解放する。
     */
    ~ZigZagElliotAlertHistoryReader() {
        this.close();
    }

    /**
     * 既存ファイルを読み取り専用で開く。ファイル作成やDDLは行わない。
     */
    bool open(const string fromFileName, const bool fromUseCommonFolder, string &fromError) {
        this.close();
        fromError = "";

        if (fromFileName == "") {
            fromError = "Alert DBファイル名が指定されていません。";
            return false;
        }

        this.database = new SqliteDatabase(fromFileName, fromUseCommonFolder);
        if (this.database == NULL || !this.database.openReadOnly()) {
            fromError = "Alert DBを読み取り専用で開けません。";
            this.close();
            return false;
        }

        return true;
    }

    /**
     * このReaderが所有する接続だけを閉じる。
     */
    void close() {
        this.clearAlertColumnCache();
        if (this.database != NULL) {
            delete this.database;
            this.database = NULL;
        }
    }

    /**
     * 同じ通貨・M5の全保存期間からRun候補を新しいID順に取得する。
     * 期間・ENTRY等の画面フィルターは適用せず、空Runや他通貨のRunを含めない。
     */
    bool selectRuns(const string fromSymbol, ZigZagElliotAlertHistoryRun &fromRuns[], string &fromError) {
        ArrayFree(fromRuns);
        fromError = "";
        if (!this.isOpen(fromError)) {
            return false;
        }

        if (fromSymbol == "") {
            fromError = "Run一覧の通貨が指定されていません。";
            return false;
        }

        int request = this.prepare(this.getRunListSql(), fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        if (!DatabaseBind(request, 0, fromSymbol)) {
            this.databaseError("bind run list", fromError);
            DatabaseFinalize(request);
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

            ZigZagElliotAlertHistoryRun item;
            if (!this.readLongValue(request, 0, item.id)
                    || !this.readTextValue(request, 1, item.startedAtText)
                    || !this.readTextValue(request, 2, item.sourceMode)
                    || !this.readTextValue(request, 3, item.strategyVersion)
                    || !this.readTimeValue(request, 4, item.firstBarTime)
                    || !this.readTimeValue(request, 5, item.lastBarTime)
                    || !this.readLongValue(request, 6, item.alertCount)
                    || !this.readLongValue(request, 7, item.entryCount)
                    || item.id <= 0 || item.firstBarTime <= 0 || item.lastBarTime < item.firstBarTime
                    || item.alertCount <= 0 || item.entryCount < 0 || item.entryCount > item.alertCount) {
                fromError = "Run一覧の保存値が不正です。";
                success = false;
                break;
            }

            int count = ArraySize(fromRuns);
            if (ArrayResize(fromRuns, count + 1) != count + 1) {
                fromError = "Run一覧のメモリを確保できません。";
                success = false;
                break;
            }

            fromRuns[count] = item;
        }

        DatabaseFinalize(request);
        if (!success) {
            ArrayFree(fromRuns);
        }

        return success;
    }

    /**
     * 同じ条件に一致する一つのRunのアラートIDをバー時刻順で取得する。
     * 開始は含み終了は含まない。日時0は無制限、Run0は最新の一致Run。
     */
    bool selectAlerts(
        const string fromSymbol, const long fromRunId,
        const datetime fromStartTime, const datetime fromEndTime,
        const bool fromEntryOnly, long &fromResolvedRunId,
        long &fromAlertIds[], string &fromError
    ) {
        ArrayFree(fromAlertIds);
        fromResolvedRunId = fromRunId;
        fromError = "";

        if (!this.isOpen(fromError)) {
            return false;
        }

        if (fromSymbol == "" || fromRunId < 0 || fromStartTime < 0 || fromEndTime < 0
                || (fromEndTime > 0 && fromEndTime <= fromStartTime)) {
            fromError = "通貨・Run・日時範囲の指定が不正です。";
            return false;
        }

        string sql = "WITH candidates AS (SELECT id,run_id,current_bar_time ";
        sql += "FROM zigzag_elliot_alerts WHERE symbol_name=?1 AND time_frame=5 AND is_alert=1 ";
        sql += "AND (?2=0 OR run_id=?2) AND (?3=0 OR current_bar_time>=?3) ";
        sql += "AND (?4=0 OR current_bar_time<?4) AND (?5=0 OR is_entry=1)) ";
        sql += "SELECT id,run_id FROM candidates WHERE run_id=(SELECT MAX(run_id) FROM candidates) ";
        sql += "ORDER BY current_bar_time,id";

        int request = this.prepare(sql, fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        if (!DatabaseBind(request, 0, fromSymbol) || !DatabaseBind(request, 1, fromRunId)
                || !DatabaseBind(request, 2, (long)fromStartTime)
                || !DatabaseBind(request, 3, (long)fromEndTime)
                || !DatabaseBind(request, 4, (int)fromEntryOnly)) {
            this.databaseError("bind alert filters", fromError);
            DatabaseFinalize(request);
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

            long alertId = 0;
            long runId = 0;
            if (!this.readLongValue(request, 0, alertId) || !this.readLongValue(request, 1, runId)
                    || alertId <= 0 || runId <= 0) {
                fromError = "アラート一覧の識別情報が不正です。";
                success = false;
                break;
            }

            int count = ArraySize(fromAlertIds);
            if (ArrayResize(fromAlertIds, count + 1) != count + 1) {
                fromError = "アラート一覧のメモリを確保できません。";
                success = false;
                break;
            }

            fromAlertIds[count] = alertId;
            fromResolvedRunId = runId;
        }

        DatabaseFinalize(request);
        if (!success) {
            ArrayFree(fromAlertIds);
            fromResolvedRunId = 0;
        }

        return success;
    }

    /**
     * 同じ検索条件で全ラベルと最新ポイントの元ラベルを一括取得する。詳細分析は読み取らない。
     * 表示値が不足する行もIDを残し、前後移動による詳細確認を可能にする。
     * 任意の実行モード・サーバー・既知時刻はRun選択前に適用する。空文字と0は制限なし。
     * 全RunではRun ID指定を使わず、解決Run IDは0。各足とも保存された採用分析を使用する。
     */
    bool selectMarkers(
        const string fromSymbol, const long fromRunId,
        const datetime fromStartTime, const datetime fromEndTime,
        const bool fromEntryOnly, long &fromResolvedRunId,
        long &fromAlertIds[], ZigZagElliotAlertHistoryMarker &fromMarkers[], string &fromError,
        const string fromSourceMode = "", const string fromSourceServer = "",
        const datetime fromKnownTime = 0, const ENUM_TIMEFRAMES fromTimeFrame = PERIOD_M5,
        const bool fromAllRuns = false, const datetime fromRefreshTime = 0
    ) {
        ArrayFree(fromAlertIds);
        ArrayFree(fromMarkers);
        long requestedRunId = fromRunId;
        if (fromAllRuns) {
            requestedRunId = 0;
        }
        fromResolvedRunId = requestedRunId;
        fromError = "";

        if (!this.isOpen(fromError)) {
            return false;
        }

        if (fromSymbol == "" || fromRunId < 0 || fromStartTime < 0 || fromEndTime < 0 || fromKnownTime < 0
                || fromRefreshTime < 0
                || (fromEndTime > 0 && fromEndTime <= fromStartTime)
                || (fromTimeFrame != PERIOD_M1 && fromTimeFrame != PERIOD_M5 && fromTimeFrame != PERIOD_M15
                    && fromTimeFrame != PERIOD_H1)) {
            fromError = "通貨・Run・日時範囲の指定が不正です。";
            return false;
        }

        string sql = "";
        if (!this.prepareMarkerSql(sql, fromError)) {
            return false;
        }

        int request = this.prepare(sql, fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        if (!DatabaseBind(request, 0, fromSymbol) || !DatabaseBind(request, 1, requestedRunId)
                || !DatabaseBind(request, 2, (long)fromStartTime)
                || !DatabaseBind(request, 3, (long)fromEndTime)
                || !DatabaseBind(request, 4, (int)fromEntryOnly)
                || !DatabaseBind(request, 5, fromSourceMode)
                || !DatabaseBind(request, 6, fromSourceServer)
                || !DatabaseBind(request, 7, (long)fromKnownTime)
                || !DatabaseBind(request, 8, (int)fromTimeFrame)
                || !DatabaseBind(request, 9, (int)fromAllRuns)
                || !DatabaseBind(request, 10, (long)fromRefreshTime)) {
            this.databaseError("bind alert filters", fromError);
            DatabaseFinalize(request);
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

            long alertId = 0;
            long runId = 0;
            if (!this.readLongValue(request, 0, alertId) || !this.readLongValue(request, 1, runId)
                    || alertId <= 0 || runId <= 0) {
                fromError = "アラート一覧の識別情報が不正です。";
                success = false;
                break;
            }

            int count = ArraySize(fromAlertIds);
            if (count > 0 && fromAlertIds[count - 1] == alertId) {
                AlertMarkerMapper::readMarkerWave(request, fromMarkers[count - 1]);
                continue;
            }

            if (ArrayResize(fromAlertIds, count + 1, 256) != count + 1
                    || ArrayResize(fromMarkers, count + 1, 256) != count + 1) {
                fromError = "アラート一覧のメモリを確保できません。";
                success = false;
                break;
            }

            fromAlertIds[count] = alertId;
            AlertMarkerMapper::readMarker(request, alertId, fromMarkers[count], fromTimeFrame);
            AlertMarkerMapper::readMarkerWave(request, fromMarkers[count]);
            if (!fromAllRuns) {
                fromResolvedRunId = runId;
            }
        }

        DatabaseFinalize(request);
        if (!success) {
            ArrayFree(fromAlertIds);
            ArrayFree(fromMarkers);
            fromResolvedRunId = 0;
        } else {
            for (int i = 0; i < ArraySize(fromMarkers); i++) {
                fromMarkers[i].text = ZigZagElliotAlertHistoryText::format(fromMarkers[i].text,
                    fromMarkers[i].timeFrame, fromMarkers[i].waves);
            }
        }

        return success;
    }

    /**
     * 通常チャートの読込条件を既存の検索処理へ渡す。マーカー配列は複製しない。
     */
    bool readMarkerChanges(const AlertMarkerReadRequest &fromRequest, AlertMarkerReadResult &fromResult,
            ZigZagElliotAlertHistoryMarker &fromMarkers[], AlertDisplayTiming *fromTiming = NULL) {
        return this.selectMarkerChanges(fromRequest.symbol, fromRequest.runId,
            fromRequest.startTime, fromRequest.endTime, fromRequest.entryOnly,
            fromRequest.sourceMode, fromRequest.sourceServer, fromRequest.knownTime,
            fromRequest.timeFrame, fromRequest.allRuns, fromRequest.refreshTime, fromRequest.previousKnownTime,
            fromRequest.previousMaxId, fromRequest.previousSchemaVersion, fromResult.resolvedRunId,
            fromMarkers, fromResult.readStart, fromResult.maxId, fromResult.schemaVersion, fromResult.error, fromTiming);
    }

    /**
     * 通常チャート用の差分範囲と一覧を同じ読取Snapshotから取得する。
     * fromRefreshTimeが0なら全体照合。スキーマ変更・ID巻戻しも全体へ戻す。
     *
     * @param fromReadStart 実際に読み直した開始時刻。0は全体照合。
     */
    bool selectMarkerChanges(const string fromSymbol, const long fromRunId,
            const datetime fromStartTime, const datetime fromEndTime, const bool fromEntryOnly,
            const string fromSourceMode, const string fromSourceServer, const datetime fromKnownTime,
            const ENUM_TIMEFRAMES fromTimeFrame, const bool fromAllRuns,
            const datetime fromRefreshTime, const datetime fromPreviousKnownTime,
            const long fromPreviousMaxId, const long fromPreviousSchemaVersion,
            long &fromResolvedRunId, ZigZagElliotAlertHistoryMarker &fromMarkers[],
            datetime &fromReadStart, long &fromMaxId, long &fromSchemaVersion, string &fromError,
            AlertDisplayTiming *fromTiming = NULL) {
        ArrayFree(fromMarkers);
        fromResolvedRunId = 0;
        fromReadStart = 0;
        fromMaxId = 0;
        fromSchemaVersion = -1;
        fromError = "";
        if (!this.isOpen(fromError)) {
            AlertDisplayTiming::mark(fromTiming, alertDisplayRange);

            return false;
        }

        if (!DatabaseExecute(this.database.getHandle(), "BEGIN")) {
            this.databaseError("begin marker changes", fromError);
            AlertDisplayTiming::mark(fromTiming, alertDisplayRange);

            return false;
        }

        bool success = this.prepareAlertColumnCache(fromError)
            && this.readMarkerMaxId(fromMaxId, fromError);
        if (success) {
            fromSchemaVersion = this.alertColumnSchemaVersion;
            if (fromRefreshTime > 0 && fromPreviousKnownTime > 0 && fromKnownTime >= fromPreviousKnownTime
                    && fromMaxId >= fromPreviousMaxId && fromSchemaVersion == fromPreviousSchemaVersion
                    && (fromAllRuns || fromRunId > 0)) {
                fromReadStart = fromRefreshTime;
                success = this.extendMarkerReadStart(fromSymbol, fromTimeFrame, fromPreviousMaxId,
                    fromPreviousKnownTime, fromKnownTime, fromReadStart, fromError);
            }
        }

        // 読み直し範囲に候補がなければ一覧の結合・順位付けを省く。既存末尾の削除は呼出側で反映する。
        bool emptyTail = success && fromReadStart > 0
            && this.isMarkerTailEmpty(fromSymbol, fromTimeFrame, fromReadStart, fromKnownTime);
        AlertDisplayTiming::mark(fromTiming, alertDisplayRange);

        long alertIds[];
        if (emptyTail) {
            if (!fromAllRuns) {
                fromResolvedRunId = fromRunId;
            }
        } else if (success) {
            success = this.selectMarkers(fromSymbol, fromRunId, fromStartTime, fromEndTime,
                fromEntryOnly, fromResolvedRunId, alertIds, fromMarkers, fromError,
                fromSourceMode, fromSourceServer, fromKnownTime, fromTimeFrame, fromAllRuns, fromReadStart);
        }

        if (success && !DatabaseExecute(this.database.getHandle(), "COMMIT")) {
            this.databaseError("end marker changes", fromError);
            success = false;
        }
        if (!success) {
            DatabaseExecute(this.database.getHandle(), "ROLLBACK");
            ArrayFree(fromMarkers);
            fromResolvedRunId = 0;
            fromReadStart = 0;
            fromMaxId = 0;
            fromSchemaVersion = -1;
            this.clearAlertColumnCache();
        }

        this.alertColumnCacheActive = false;

        return success;
    }

    /**
     * 一つのアラートの元分析と補正分析を同じ保存状態から読み取る。
     */
    bool loadSnapshot(const long fromAlertId, ZigZagElliotAlertHistorySnapshot &fromSnapshot, string &fromError) {
        fromSnapshot.clear();
        fromError = "";

        if (!this.isOpen(fromError)) {
            return false;
        }

        if (fromAlertId <= 0) {
            fromError = "アラートIDが不正です。";
            return false;
        }

        ResetLastError();
        if (!DatabaseExecute(this.database.getHandle(), "BEGIN")) {
            this.databaseError("begin snapshot", fromError);
            return false;
        }

        bool success = this.prepareAlertColumnCache(fromError)
            && this.loadSnapshotRows(fromAlertId, fromSnapshot, fromError);

        if (success) {
            ResetLastError();
            success = DatabaseExecute(this.database.getHandle(), "COMMIT");
            if (!success) {
                this.databaseError("end snapshot", fromError);
            }
        }

        if (!success) {
            DatabaseExecute(this.database.getHandle(), "ROLLBACK");
            fromSnapshot.clear();
            this.clearAlertColumnCache();
        }

        this.alertColumnCacheActive = false;

        return success;
    }

private:
    /** 所有する読取専用接続。 */
    SqliteDatabase *database;

    /** 内部DB診断用ロガー。 */
    Logger logger;

    /** この接続で最後に確認したスキーマ番号。未確認は-1。 */
    long alertColumnSchemaVersion;

    /** 保存アラートの列一覧。JPY換算読取にも共有する。 */
    string alertColumns;

    /** スキーマ確認済みの読取Snapshot内だけでキャッシュを使用する。 */
    bool alertColumnCacheActive;

    /**
     * 遅延追加・M1置換を反映した開始位置から、一覧と同じ読取Snapshotで候補の有無を調べる。
     * Run・ENTRY等で絞る前の広い条件を使い、1行でもある場合や確認失敗時は通常検索する。
     */
    bool isMarkerTailEmpty(const string fromSymbol, const ENUM_TIMEFRAMES fromTimeFrame,
            const datetime fromReadStart, const datetime fromKnownTime) {
        string sql = AlertMarkerSqlBuilder::getMarkerTailSql();
        string error = "";
        int request = this.prepare(sql, error);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool hasRow = false;
        bool success = DatabaseBind(request, 0, fromSymbol)
            && DatabaseBind(request, 1, (int)fromTimeFrame)
            && DatabaseBind(request, 2, (long)fromReadStart)
            && DatabaseBind(request, 3, (long)fromKnownTime)
            && this.readNext(request, hasRow, error);
        DatabaseFinalize(request);

        return success && !hasRow;
    }

    /**
     * 同じSnapshotで保存IDの上限を取得する。後続コミットの追加を既読にしない。
     */
    bool readMarkerMaxId(long &fromMaxId, string &fromError) {
        int request = this.prepare(AlertMarkerSqlBuilder::getMarkerMaxIdSql(), fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool hasRow = false;
        bool success = this.readNext(request, hasRow, fromError) && hasRow
            && this.readLongValue(request, 0, fromMaxId) && fromMaxId >= 0;
        DatabaseFinalize(request);
        if (!success && fromError == "") {
            fromError = "アラート一覧の保存ID上限を確認できません。";
        }

        return success;
    }

    /**
     * 遅れて追加された古い時刻やM1の置換元を、再読込範囲へ含める。
     */
    bool extendMarkerReadStart(const string fromSymbol, const ENUM_TIMEFRAMES fromTimeFrame,
            const long fromPreviousMaxId, const datetime fromPreviousKnownTime, const datetime fromKnownTime,
            datetime &fromReadStart, string &fromError) {
        int request = this.prepare(AlertMarkerSqlBuilder::getMarkerChangeStartSql(), fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool hasRow = false;
        long changedStart = 0;
        bool success = DatabaseBind(request, 0, fromSymbol)
            && DatabaseBind(request, 1, (int)fromTimeFrame)
            && DatabaseBind(request, 2, fromPreviousMaxId)
            && DatabaseBind(request, 3, (long)fromPreviousKnownTime)
            && DatabaseBind(request, 4, (long)fromKnownTime)
            && this.readNext(request, hasRow, fromError) && hasRow
            && this.readLongValue(request, 0, changedStart);
        DatabaseFinalize(request);
        if (!success) {
            if (fromError == "") {
                fromError = "アラート一覧の差分範囲を確認できません。";
            }

            return false;
        }
        if (changedStart >= 0 && changedStart < fromReadStart) {
            fromReadStart = (datetime)changedStart;
        }

        return true;
    }

    /**
     * 接続変更・読取失敗時に列情報を無効化する。
     */
    void clearAlertColumnCache() {
        this.alertColumnSchemaVersion = -1;
        this.alertColumns = "";
        this.alertColumnCacheActive = false;
    }

    /**
     * BEGIN後の同じ読取Snapshotでスキーマ変更を確認する。データ行の追加だけでは破棄しない。
     */
    bool prepareAlertColumnCache(string &fromError) {
        this.alertColumnCacheActive = false;
        int request = this.prepare("PRAGMA main.schema_version", fromError);
        if (request == INVALID_HANDLE) {
            this.clearAlertColumnCache();

            return false;
        }

        bool hasRow = false;
        long schemaVersion = -1;
        bool success = this.readNext(request, hasRow, fromError) && hasRow
            && this.readLongValue(request, 0, schemaVersion) && schemaVersion >= 0;
        DatabaseFinalize(request);
        if (!success) {
            this.clearAlertColumnCache();
            if (fromError == "") {
                fromError = "DBのスキーマ情報を確認できません。";
            }

            return false;
        }

        if (this.alertColumnSchemaVersion != schemaVersion) {
            this.alertColumns = "";
        }
        this.alertColumnSchemaVersion = schemaVersion;
        this.alertColumnCacheActive = true;

        return true;
    }

    /**
     * 保存された同銘柄M5アラートだけでRun件数と保存範囲を集計する。
     */
    string getRunListSql() {
        string sql = "SELECT r.id,r.started_at_text,r.source_mode,r.strategy_version,";
        sql += "MIN(a.current_bar_time),MAX(a.current_bar_time),COUNT(*),";
        sql += "SUM(CASE WHEN a.is_entry=1 THEN 1 ELSE 0 END) ";
        sql += "FROM zigzag_elliot_alerts a JOIN zigzag_elliot_alert_runs r ON r.id=a.run_id ";
        sql += "WHERE a.symbol_name=? AND a.time_frame=5 AND a.is_alert=1 ";
        sql += "GROUP BY r.id ORDER BY r.id DESC";

        return sql;
    }

    /**
     * 同じ読取接続で列の有無を確認し、旧形式を含む一覧のSQLを準備する。
     */
    bool prepareMarkerSql(string &fromSql, string &fromError) {
        string correctionColumns = "";
        if (!this.tableColumns("zigzag_elliot_alert_corrections", correctionColumns, fromError)) {
            return false;
        }

        bool hasCorrections = correctionColumns != ",";
        string correctionProjection = "";
        if (hasCorrections) {
            string reason = "";
            if (!this.projection("zigzag_elliot_alert_corrections",
                    "correction_status,selected_alert_text,correction_time_frame,original_direction,corrected_direction,selected_analysis",
                    "c.", false, correctionProjection, reason, fromError)) {
                if (fromError != "") {
                    return false;
                }

                // 必須列が途中まで見つかった場合も不完全な補正として扱う。
                correctionProjection = "";
            }
        }

        string originalFrames = "";
        string correctedFrames = "";
        if (!this.markerFrameSource("zigzag_elliot_alert_timeframes", false, originalFrames, fromError)
                || !this.markerFrameSource("zigzag_elliot_alert_corrected_timeframes", true, correctedFrames, fromError)) {
            return false;
        }

        fromSql = AlertMarkerSqlBuilder::build(hasCorrections, correctionProjection, originalFrames, correctedFrames);

        return true;
    }

    /**
     * 全ラベル用の時間足概要を構成する。旧形式で欠けた列をSELLや未確定へ変換しない。
     */
    bool markerFrameSource(const string fromTable, const bool fromCorrected, string &fromSql, string &fromError) {
        fromSql = "";

        string columns = "";
        if (!this.tableColumns(fromTable, columns, fromError)) {
            return false;
        }

        if (StringFind(columns, ",alert_id,") < 0 || StringFind(columns, ",time_frame,") < 0) {
            return true;
        }

        string pointTable = "zigzag_elliot_alert_points";
        if (fromCorrected) {
            pointTable = "zigzag_elliot_alert_corrected_points";
        }
        string pointColumns = "";
        if (!this.tableColumns(pointTable, pointColumns, fromError)) {
            return false;
        }

        fromSql = AlertMarkerSqlBuilder::frameSource(fromTable, fromCorrected, columns, pointTable, pointColumns);

        return true;
    }

    /**
     * 接続状態を確認する。
     */
    bool isOpen(string &fromError) {
        if (this.database == NULL || !this.database.isOpen()) {
            fromError = "Alert DBが開かれていません。";
            return false;
        }

        return true;
    }

    /**
     * 内部エラーはログへ記録し、画面には短い理由を返す。
     */
    void databaseError(const string fromOperation, string &fromError) {
        int errorCode = GetLastError();
        this.logger.error(__FUNCTION__, StringFormat("alert history read failed. operation=%s error=%d", fromOperation, errorCode));
        fromError = "Alert DBの読み取りに失敗しました。";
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
     * 行終端と実際の読取失敗を区別する。
     */
    bool readNext(const int fromRequest, bool &fromHasRow, string &fromError) {
        ResetLastError();
        fromHasRow = DatabaseRead(fromRequest);
        if (fromHasRow) {
            return true;
        }

        int errorCode = GetLastError();
        if (errorCode == ERR_DATABASE_NO_MORE_DATA) {
            return true;
        }

        this.databaseError("read next", fromError);

        return false;
    }

    /**
     * INTEGERを型変換で補完せず読み取る。
     */
    bool readLongValue(const int fromRequest, const int fromColumn, long &fromValue) {
        return SqliteColumnReader::readLongValue(fromRequest, fromColumn, fromValue);
    }

    /**
     * 32bit整数と状態フラグの範囲を検証する。
     */
    bool readIntValue(const int fromRequest, const int fromColumn, int &fromValue, const bool fromFlag = false) {
        if (fromFlag) {
            return SqliteColumnReader::readFlag(fromRequest, fromColumn, fromValue);
        }

        return SqliteColumnReader::readIntValue(fromRequest, fromColumn, fromValue);
    }

    /**
     * 保存された整数日時を読み取る。
     */
    bool readTimeValue(const int fromRequest, const int fromColumn, datetime &fromValue) {
        return SqliteColumnReader::readTimeValue(fromRequest, fromColumn, fromValue);
    }

    /**
     * NULLや非有限値を価格の0へ変換しない。
     */
    bool readDoubleValue(const int fromRequest, const int fromColumn, double &fromValue) {
        return SqliteColumnReader::readDoubleValue(fromRequest, fromColumn, fromValue);
    }

    /**
     * TEXTを型変換で補完せず読み取る。
     */
    bool readTextValue(const int fromRequest, const int fromColumn, string &fromValue) {
        return SqliteColumnReader::readTextValue(fromRequest, fromColumn, fromValue);
    }

    /**
     * 固定テーブル名の列一覧を読み取る。存在しない場合は空文字。
     */
    bool tableColumns(const string fromTable, string &fromColumns, string &fromError) {
        bool useCache = this.alertColumnCacheActive && fromTable == "zigzag_elliot_alerts";
        if (useCache && this.alertColumns != "") {
            fromColumns = this.alertColumns;

            return true;
        }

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

            string columnName = "";
            if (!this.readTextValue(request, 1, columnName)) {
                fromError = "DBの列情報を確認できません。";
                success = false;
                break;
            }

            fromColumns += columnName + ",";
        }

        DatabaseFinalize(request);
        if (success && useCache && fromColumns != ",") {
            this.alertColumns = fromColumns;
        }

        return success;
    }

    /**
     * 必須列を確認し固定順のSELECT列を構成する。欠損理由はDBエラーと分離する。
     */
    bool projection(const string fromTable, const string fromRequired, const string fromAlias,
                    const bool fromAllowLegacyTimeFrame, string &fromProjection, string &fromReason, string &fromError) {
        fromProjection = "";
        fromReason = "";

        string columns = "";
        if (!this.tableColumns(fromTable, columns, fromError)) {
            return false;
        }

        // 値動き列が一部だけ存在するDBでも、未記録の項目を有効値として扱わない。
        string movementColumnNames = ZigZagElliotAlertTimeFrameMapper::getPriceMovementColumns();
        string priceMovementColumns = "," + movementColumnNames + ",";
        bool hasPriceMovementColumns = true;
        if (fromAllowLegacyTimeFrame) {
            string movementColumns[];
            int movementColumnCount = StringSplit(movementColumnNames, ',', movementColumns);
            for (int i = 0; i < movementColumnCount; i++) {
                if (StringFind(columns, "," + movementColumns[i] + ",") < 0) {
                    hasPriceMovementColumns = false;
                    break;
                }
            }
        }

        string required[];
        int count = StringSplit(fromRequired, ',', required);
        for (int i = 0; i < count; i++) {
            if (i > 0) {
                fromProjection += ",";
            }
            if (fromAllowLegacyTimeFrame && !hasPriceMovementColumns
                    && StringFind(priceMovementColumns, "," + required[i] + ",") >= 0) {
                fromProjection += "0 AS " + required[i];
            } else if (StringFind(columns, "," + required[i] + ",") >= 0) {
                fromProjection += fromAlias + required[i];
            } else if (fromAllowLegacyTimeFrame && StringFind(required[i], "parent_") == 0) {
                fromProjection += "NULL AS " + required[i];
            } else if (fromAllowLegacyTimeFrame && (required[i] == "is_ema200_buy" || required[i] == "is_ema200_sell")) {
                fromProjection += "0 AS " + required[i];
            } else {
                fromReason = "保存形式に必要な項目がありません: " + required[i];
                return false;
            }
        }

        return true;
    }

    /**
     * IDをバインドしたSELECTを準備する。
     */
    int prepareIdQuery(const string fromSql, const long fromId, string &fromError) {
        int request = this.prepare(fromSql, fromError);
        if (request != INVALID_HANDLE && !DatabaseBind(request, 0, fromId)) {
            this.databaseError("bind id", fromError);
            DatabaseFinalize(request);
            return INVALID_HANDLE;
        }

        return request;
    }

    /**
     * 親AlertとRunを一意に特定する。
     */
    bool loadParents(const long fromAlertId, ZigZagElliotAlertHistorySnapshot &fromSnapshot, string &fromError) {
        string columns = "";
        string reason = "";
        if (!this.projection("zigzag_elliot_alerts", ZigZagElliotAlertMapper::getSelectColumns(),
                "", false, columns, reason, fromError)) {
            if (fromError == "") {
                fromError = "元アラート: " + reason;
            }
            return false;
        }

        int request = this.prepareIdQuery("SELECT " + columns + " FROM zigzag_elliot_alerts WHERE id=?", fromAlertId, fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool hasRow = false;
        bool success = this.readNext(request, hasRow, fromError);
        if (success && (!hasRow || !ZigZagElliotAlertMapper::readEntity(request, fromSnapshot.alert))) {
            fromError = "元アラートが存在しないか保存値が不正です。";
            success = false;
        }
        if (success && (!this.readNext(request, hasRow, fromError) || hasRow)) {
            if (fromError == "") {
                fromError = "元アラートの識別子が重複しています。";
            }
            success = false;
        }

        DatabaseFinalize(request);
        if (!success) {
            return false;
        }

        bool isTimeFrameValid = fromSnapshot.alert.timeFrame == PERIOD_M5
            && fromSnapshot.alert.timeFrameText == "M5";
        if (fromSnapshot.alert.timeFrame == PERIOD_M1) {
            isTimeFrameValid = fromSnapshot.alert.timeFrameText == "M1";
        }
        if (fromSnapshot.alert.timeFrame == PERIOD_M15) {
            isTimeFrameValid = fromSnapshot.alert.timeFrameText == "M15";
        }
        if (fromSnapshot.alert.timeFrame == PERIOD_H1) {
            isTimeFrameValid = fromSnapshot.alert.timeFrameText == "H1";
        }
        if (fromSnapshot.alert.id != fromAlertId || fromSnapshot.alert.runId <= 0 || !isTimeFrameValid
                || fromSnapshot.alert.isAlert != 1 || fromSnapshot.alert.symbolName == ""
                || (fromSnapshot.alert.side != "BUY" && fromSnapshot.alert.side != "SELL")
                || fromSnapshot.alert.currentBarTime <= 0 || fromSnapshot.alert.serverTime <= 0
                || fromSnapshot.alert.referencePrice <= 0 || fromSnapshot.alert.riskPips < 0
                || fromSnapshot.alert.isStopLossAvailable != (int)(fromSnapshot.alert.stopLoss > 0)
                || (fromSnapshot.alert.isStopLossAvailable == 0 && fromSnapshot.alert.riskPips != 0)) {
            fromError = "元アラートの時間足・方向・日時・価格が不正です。";
            return false;
        }

        if (!this.projection("zigzag_elliot_alert_runs", ZigZagElliotAlertRunMapper::getSelectColumns(),
                "", false, columns, reason, fromError)) {
            if (fromError == "") {
                fromError = "Run: " + reason;
            }
            return false;
        }

        request = this.prepareIdQuery("SELECT " + columns + " FROM zigzag_elliot_alert_runs WHERE id=?", fromSnapshot.alert.runId, fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        success = this.readNext(request, hasRow, fromError);
        if (success && (!hasRow || !ZigZagElliotAlertRunMapper::readEntity(request, fromSnapshot.run))) {
            fromError = "保存元Runが存在しないか保存値が不正です。";
            success = false;
        }
        if (success && (!this.readNext(request, hasRow, fromError) || hasRow)) {
            if (fromError == "") {
                fromError = "保存元Runの識別子が重複しています。";
            }
            success = false;
        }

        DatabaseFinalize(request);

        return success;
    }

    /**
     * 元と補正それぞれのテーブルだけを結合して分析行を取得する。
     */
    bool loadAnalysis(const long fromAlertId, const bool fromCorrected,
                      ZigZagElliotAlertTimeFrameEntity &fromTimeFrames[], ZigZagElliotAlertPointEntity &fromPoints[],
                      string &fromReason, string &fromError) {
        ArrayFree(fromTimeFrames);
        ArrayFree(fromPoints);
        fromReason = "";

        string frameTable = "zigzag_elliot_alert_timeframes";
        string pointTable = "zigzag_elliot_alert_points";
        if (fromCorrected) {
            frameTable = "zigzag_elliot_alert_corrected_timeframes";
            pointTable = "zigzag_elliot_alert_corrected_points";
        }
        string frameProjection = "";
        string pointProjection = "";
        if (!this.projection(frameTable, ZigZagElliotAlertTimeFrameMapper::getSelectColumns(),
                "", true, frameProjection, fromReason, fromError)
                || !this.projection(pointTable, ZigZagElliotAlertPointMapper::getSelectColumns(),
                "p.", false, pointProjection, fromReason, fromError)) {
            return fromError == "";
        }

        int request = this.prepareIdQuery("SELECT " + frameProjection + " FROM " + frameTable
            + " WHERE alert_id=? ORDER BY time_frame_order,id", fromAlertId, fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool hasRow = false;
        bool success = true;
        while (true) {
            if (!this.readNext(request, hasRow, fromError)) {
                success = false;
                break;
            }
            if (!hasRow) {
                break;
            }

            ZigZagElliotAlertTimeFrameEntity entity;
            if (!ZigZagElliotAlertTimeFrameMapper::readEntity(request, entity)) {
                fromReason = "時間足の保存値または型が不正です。";
                continue;
            }

            int count = ArraySize(fromTimeFrames);
            if (ArrayResize(fromTimeFrames, count + 1) != count + 1) {
                fromError = "時間足のメモリを確保できません。";
                success = false;
                break;
            }

            fromTimeFrames[count] = entity;
        }

        DatabaseFinalize(request);
        if (!success) {
            return false;
        }

        request = this.prepareIdQuery("SELECT " + pointProjection + ",tf.time_frame FROM " + frameTable
            + " tf INNER JOIN " + pointTable + " p ON p.alert_timeframe_id=tf.id WHERE tf.alert_id=?"
            + " ORDER BY tf.time_frame_order,p.point_order,p.id", fromAlertId, fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        while (true) {
            if (!this.readNext(request, hasRow, fromError)) {
                success = false;
                break;
            }
            if (!hasRow) {
                break;
            }

            ZigZagElliotAlertPointEntity entity;
            if (!ZigZagElliotAlertPointMapper::readEntity(request, entity)
                    || !this.readIntValue(request, DatabaseColumnsCount(request) - 1, entity.timeFrame)) {
                fromReason = "波動ポイントの保存値または型が不正です。";
                continue;
            }

            int count = ArraySize(fromPoints);
            if (ArrayResize(fromPoints, count + 1) != count + 1) {
                fromError = "波動ポイントのメモリを確保できません。";
                success = false;
                break;
            }

            fromPoints[count] = entity;
        }

        DatabaseFinalize(request);

        return success;
    }

    /**
     * 補正メタデータを読み取る。テーブルや行がない場合は未記録。
     */
    bool loadCorrection(ZigZagElliotAlertHistorySnapshot &fromSnapshot, string &fromError) {
        string tableColumns = "";
        if (!this.tableColumns("zigzag_elliot_alert_corrections", tableColumns, fromError)) {
            return false;
        }

        if (tableColumns == ",") {
            return true;
        }

        string columns = "";
        if (!this.projection("zigzag_elliot_alert_corrections", ZigZagElliotAlertCorrectionMapper::getSelectColumns(), "", false,
                columns, fromSnapshot.correctionReason, fromError)) {
            fromSnapshot.correctionStatus = "INCOMPLETE";
            return fromError == "";
        }

        int request = this.prepareIdQuery("SELECT " + columns + " FROM zigzag_elliot_alert_corrections WHERE alert_id=?",
            fromSnapshot.alert.id, fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool hasRow = false;
        bool success = this.readNext(request, hasRow, fromError);
        if (success && hasRow) {
            if (!ZigZagElliotAlertCorrectionMapper::readEntity(request, fromSnapshot.correction)) {
                fromSnapshot.correctionStatus = "INCOMPLETE";
                fromSnapshot.correctionReason = "補正情報の保存値または型が不正です。";
            } else {
                fromSnapshot.correctionStatus = fromSnapshot.correction.correctionStatus;
            }
            if (!this.readNext(request, hasRow, fromError)) {
                success = false;
            } else if (hasRow) {
                fromSnapshot.correctionStatus = "INCOMPLETE";
                fromSnapshot.correctionReason = "補正情報の識別子が重複しています。";
            }
        }

        DatabaseFinalize(request);

        return success;
    }

    /**
     * 一括読取を行い、壊れた分析配列は表示対象から除く。
     */
    bool loadSnapshotRows(const long fromAlertId, ZigZagElliotAlertHistorySnapshot &fromSnapshot, string &fromError) {
        if (!this.loadParents(fromAlertId, fromSnapshot, fromError)) {
            return false;
        }

        if (!JpyPipConversionDao::load(this.database.getHandle(), "zigzag_elliot_alerts",
                fromAlertId, fromSnapshot.jpyConversion, this.alertColumns)) {
            fromError = "保存時JPY換算情報の読取に失敗しました。";

            return false;
        }

        if (!H1RangeWarningDao::load(this.database.getHandle(), fromAlertId,
                fromSnapshot.jpyConversion, fromSnapshot.alert.h1RangeWarning)) {
            fromError = "保存時H1値幅注意の読取に失敗しました。";

            return false;
        }

        if (!this.loadStrength(fromSnapshot, fromError)) {
            return false;
        }

        if (!this.loadJudgment(fromSnapshot, fromError)) {
            return false;
        }

        if (!this.loadAnalysis(fromAlertId, false, fromSnapshot.originalTimeFrames, fromSnapshot.originalPoints,
                fromSnapshot.originalReason, fromError)) {
            return false;
        }

        if (fromSnapshot.originalReason == "") {
            fromSnapshot.originalAvailable = AlertAnalysisValidator::validateAnalysis(fromSnapshot.alert, fromSnapshot.originalTimeFrames,
                fromSnapshot.originalPoints, fromSnapshot.alert.signalReferencePointTime, 0, false, fromSnapshot.originalReason);
        }

        if (!this.loadCorrection(fromSnapshot, fromError)) {
            return false;
        }

        if (AlertCorrectionValidator::shouldLoadCorrected(fromSnapshot)) {
            if (!this.loadAnalysis(fromAlertId, true, fromSnapshot.correctedTimeFrames, fromSnapshot.correctedPoints,
                    fromSnapshot.correctionReason, fromError)) {
                return false;
            }

            AlertCorrectionValidator::validateSelection(fromSnapshot);
        }

        if (!fromSnapshot.originalAvailable) {
            ArrayFree(fromSnapshot.originalTimeFrames);
            ArrayFree(fromSnapshot.originalPoints);
        }
        if (fromSnapshot.correctionStatus != "APPLIED") {
            ArrayFree(fromSnapshot.correctedTimeFrames);
            ArrayFree(fromSnapshot.correctedPoints);
        }

        return true;
    }

    /**
     * 判定詳細の任意列を同じ読取トランザクションで取得する。
     * 旧DBの列不足や不正値は状態に残し、波動表示を妨げない。
     */
    bool loadJudgment(ZigZagElliotAlertHistorySnapshot &fromSnapshot, string &fromError) {
        fromSnapshot.judgmentState = "未記録";
        string fields = "is_judge,is_entry_count_match,is_entry_wave,close_ema200_diff_pips,"
            + "max_close_ema200_diff_pips,is_ema200_distance_within";
        string columns = "";
        if (!this.tableColumns("zigzag_elliot_alerts", columns, fromError)) {
            return false;
        }

        string names[];
        int count = StringSplit(fields, ',', names);
        for (int i = 0; i < count; i++) {
            if (StringFind(columns, "," + names[i] + ",") < 0) {
                return true;
            }
        }

        int request = this.prepareIdQuery("SELECT " + fields + " FROM zigzag_elliot_alerts WHERE id=?",
            fromSnapshot.alert.id, fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool hasRow = false;
        bool success = this.readNext(request, hasRow, fromError);
        if (success && hasRow) {
            this.readJudgment(request, fromSnapshot);
        }

        DatabaseFinalize(request);

        return success;
    }

    /**
     * 任意列を全件検証した場合だけ反映し、未読の0を不合格として表示しない。
     */
    void readJudgment(const int fromRequest, ZigZagElliotAlertHistorySnapshot &fromSnapshot) {
        ZigZagElliotAlertEntity value = fromSnapshot.alert;
        fromSnapshot.judgmentState = "保存値不正";
        if (!this.readIntValue(fromRequest, 0, value.isJudge, true)
                || !this.readIntValue(fromRequest, 1, value.isEntryCountMatch, true)
                || !this.readIntValue(fromRequest, 2, value.isEntryWave, true)
                || !this.readDoubleValue(fromRequest, 3, value.closeEma200DiffPips)
                || !this.readDoubleValue(fromRequest, 4, value.maxCloseEma200DiffPips)
                || !this.readIntValue(fromRequest, 5, value.isEma200DistanceWithin, true)
                || value.closeEma200DiffPips < 0 || value.maxCloseEma200DiffPips < 0) {
            return;
        }

        fromSnapshot.alert = value;
        fromSnapshot.judgmentState = "取得済み";
    }

    /**
     * アラート時に保存した通貨強弱を同じ読取トランザクションで取得する。
     * 旧DBの列不足と不正値は状態として返し、保存波動の読取を妨げない。
     */
    bool loadStrength(ZigZagElliotAlertHistorySnapshot &fromSnapshot, string &fromError) {
        fromSnapshot.strengthState = "未記録";
        string columns = "";
        if (!this.tableColumns("zigzag_elliot_alerts", columns, fromError)) {
            return false;
        }

        string fields = "is_currency_strength_enabled,is_currency_strength_available,currency_strength_status,"
            + "currency_strength_calculation_version,currency_strength_run_id,currency_strength_source_mode,"
            + "currency_strength_target_m5_bar_time,currency_strength_m5_bar_time,base_currency,quote_currency,"
            + "base_long_medium_rank,quote_long_medium_rank,base_medium_short_rank,quote_medium_short_rank,"
            + "long_medium_rank_difference,medium_short_rank_difference";
        string names[];
        int count = StringSplit(fields, ',', names);
        for (int i = 0; i < count; i++) {
            if (StringFind(columns, "," + names[i] + ",") < 0) {
                return true;
            }
        }

        int request = this.prepareIdQuery("SELECT " + fields + " FROM zigzag_elliot_alerts WHERE id=?",
            fromSnapshot.alert.id, fromError);
        if (request == INVALID_HANDLE) {
            return false;
        }

        bool hasRow = false;
        bool success = this.readNext(request, hasRow, fromError);
        if (success && hasRow) {
            this.readStrength(request, fromSnapshot);
        }

        DatabaseFinalize(request);

        return success;
    }

    /**
     * 有効フラグ・順位・順位差・参照時刻を検証し、未取得を順位0で表示しない。
     */
    void readStrength(const int fromRequest, ZigZagElliotAlertHistorySnapshot &fromSnapshot) {
        ZigZagElliotAlertEntity value = fromSnapshot.alert;
        fromSnapshot.strengthState = "取得不可（保存値不正）";
        if (!this.readIntValue(fromRequest, 0, value.isCurrencyStrengthEnabled, true)
                || !this.readIntValue(fromRequest, 1, value.isCurrencyStrengthAvailable, true)) {
            return;
        }

        if (value.isCurrencyStrengthEnabled == 0) {
            fromSnapshot.strengthState = "フィルターOFF";
            return;
        }

        if (value.isCurrencyStrengthAvailable == 0) {
            fromSnapshot.strengthState = "取得不可";
            return;
        }

        if (!this.readIntValue(fromRequest, 2, value.currencyStrengthStatus)
                || !this.readTextValue(fromRequest, 3, value.currencyStrengthCalculationVersion)
                || !this.readLongValue(fromRequest, 4, value.currencyStrengthRunId)
                || !this.readTextValue(fromRequest, 5, value.currencyStrengthSourceMode)
                || !this.readTimeValue(fromRequest, 6, value.currencyStrengthTargetM5BarTime)
                || !this.readTimeValue(fromRequest, 7, value.currencyStrengthM5BarTime)
                || !this.readTextValue(fromRequest, 8, value.baseCurrency)
                || !this.readTextValue(fromRequest, 9, value.quoteCurrency)
                || !this.readIntValue(fromRequest, 10, value.baseLongMediumRank)
                || !this.readIntValue(fromRequest, 11, value.quoteLongMediumRank)
                || !this.readIntValue(fromRequest, 12, value.baseMediumShortRank)
                || !this.readIntValue(fromRequest, 13, value.quoteMediumShortRank)
                || !this.readIntValue(fromRequest, 14, value.longMediumRankDifference)
                || !this.readIntValue(fromRequest, 15, value.mediumShortRankDifference)) {
            return;
        }

        if (value.baseCurrency == "" || value.quoteCurrency == "" || value.baseCurrency == value.quoteCurrency
                || value.baseLongMediumRank < 1 || value.baseLongMediumRank > 8
                || value.quoteLongMediumRank < 1 || value.quoteLongMediumRank > 8
                || value.baseMediumShortRank < 1 || value.baseMediumShortRank > 8
                || value.quoteMediumShortRank < 1 || value.quoteMediumShortRank > 8
                || value.longMediumRankDifference != value.quoteLongMediumRank - value.baseLongMediumRank
                || value.mediumShortRankDifference != value.quoteMediumShortRank - value.baseMediumShortRank
                || value.currencyStrengthM5BarTime <= 0
                || value.currencyStrengthM5BarTime > value.currencyStrengthTargetM5BarTime
                || value.currencyStrengthTargetM5BarTime > value.serverTime) {
            return;
        }

        fromSnapshot.alert = value;
        fromSnapshot.strengthState = "取得済み";
    }
};

#endif
