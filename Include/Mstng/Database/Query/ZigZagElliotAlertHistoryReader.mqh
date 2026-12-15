//+------------------------------------------------------------------+
//|                               ZigZagElliotAlertHistoryReader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DATABASE_QUERY_ZIGZAG_ELLIOT_ALERT_HISTORY_READER_MQH
#define MSTNG_DATABASE_QUERY_ZIGZAG_ELLIOT_ALERT_HISTORY_READER_MQH

#include <Mstng\Database\Dao\H1RangeWarningDao.mqh>
#include <Mstng\Database\Dao\JpyPipConversionDao.mqh>
#include <Mstng\Database\SqliteDatabase.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryText.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Oscillator\PriceMovementInfo.mqh>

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

        string correctionColumns = "";
        if (!this.tableColumns("zigzag_elliot_alert_corrections", correctionColumns, fromError)) {
            return false;
        }

        string correctionProjection = "NULL,'',0,'','',''";
        string correctionJoin = "";
        if (correctionColumns != ",") {
            string reason = "";
            if (this.projection("zigzag_elliot_alert_corrections",
                    "correction_status,selected_alert_text,correction_time_frame,original_direction,corrected_direction,selected_analysis",
                    "c.", false, correctionProjection, reason, fromError)) {
                correctionJoin = " LEFT JOIN zigzag_elliot_alert_corrections c ON c.alert_id=a.id";
            } else {
                if (fromError != "") {
                    return false;
                }

                correctionProjection = "'INCOMPLETE','',0,'','',''";
            }
        }

        string originalFrames = "";
        string correctedFrames = "";
        if (!this.markerFrameSource("zigzag_elliot_alert_timeframes", false, originalFrames, fromError)
                || !this.markerFrameSource("zigzag_elliot_alert_corrected_timeframes", true, correctedFrames, fromError)) {
            return false;
        }

        string frameFilter = " WHERE alert_id IN (SELECT id FROM selected)";
        if (originalFrames != "") {
            originalFrames += frameFilter;
        }
        if (correctedFrames != "") {
            correctedFrames += frameFilter;
        }
        string frameSource = originalFrames;
        if (correctedFrames != "") {
            if (frameSource != "") {
                frameSource += " UNION ALL ";
            }
            frameSource += correctedFrames;
        }
        if (frameSource == "") {
            frameSource = "SELECT NULL AS alert_id,0 AS corrected,NULL AS time_frame,NULL AS is_buy,"
                + "NULL AS is_ema200_buy,NULL AS is_ema200_sell,NULL AS latest_elliot_label,"
                + "NULL AS latest_sub_elliot_index,NULL AS latest_sub_elliot_label,NULL AS is_wave_confirmed,"
                + "NULL AS original_wave WHERE 0";
        }
        string selectedFrameKind = "0";
        if (correctionJoin != "") {
            selectedFrameKind = "CASE WHEN c.correction_status='APPLIED' AND c.selected_analysis='CORRECTED' THEN 1 ELSE 0 END";
        }

        string sql = "WITH candidates AS (SELECT id,run_id,current_bar_time,server_time,jst_time,side,is_entry,entry_result,alert_text,market_signal_key FROM zigzag_elliot_alerts ";
        sql += "WHERE symbol_name=?1 AND time_frame=?9 AND is_alert=1 ";
        sql += "AND (?2=0 OR run_id=?2) AND (?3=0 OR current_bar_time>=?3) ";
        sql += "AND (?4=0 OR current_bar_time<?4) AND (?5=0 OR is_entry=1) ";
        sql += "AND (?6='' OR EXISTS(SELECT 1 FROM zigzag_elliot_alert_runs r WHERE r.id=run_id AND r.source_mode=?6)) ";
        sql += "AND (?7='' OR EXISTS(SELECT 1 FROM zigzag_elliot_alert_runs r WHERE r.id=run_id AND r.source_server=?7)) ";
        sql += "AND (?8=0 OR (current_bar_time<=?8 AND server_time<=?8))) ";
        sql += ",scoped AS (SELECT * FROM candidates WHERE ?10=1 OR run_id=(SELECT MAX(run_id) FROM candidates)) ";
        // M1は検索条件内の同一シグナルについて、判定日時・IDが最新の保存値を採用する。
        sql += ",ranked AS (SELECT * FROM scoped a WHERE ?9<>1 OR COALESCE(a.market_signal_key,'')='' ";
        sql += "OR a.id=(SELECT b.id FROM scoped b WHERE b.market_signal_key=a.market_signal_key ORDER BY b.server_time DESC,b.id DESC LIMIT 1)) ";
        sql += ",selected AS (SELECT * FROM ranked WHERE ?11=0 OR current_bar_time>=?11) ";
        sql += "SELECT a.id,a.run_id,a.current_bar_time,a.server_time,a.jst_time,a.side,a.is_entry,a.entry_result,a.alert_text,";
        sql += "(SELECT CASE WHEN COUNT(*)=1 THEN current_open ELSE NULL END ";
        sql += "FROM zigzag_elliot_alert_timeframes WHERE alert_id=a.id AND time_frame=?9),";
        sql += correctionProjection + ",tf.time_frame,tf.is_buy,tf.is_ema200_buy,tf.is_ema200_sell,"
            + "tf.latest_elliot_label,tf.latest_sub_elliot_index,tf.latest_sub_elliot_label,tf.is_wave_confirmed,tf.original_wave";
        sql += " FROM selected a" + correctionJoin;
        sql += " LEFT JOIN (" + frameSource + ") tf ON tf.alert_id=a.id AND tf.corrected=" + selectedFrameKind;
        sql += " ORDER BY a.current_bar_time,a.id,tf.time_frame";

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
                this.readMarkerWave(request, fromMarkers[count - 1]);
                continue;
            }

            if (ArrayResize(fromAlertIds, count + 1, 256) != count + 1
                    || ArrayResize(fromMarkers, count + 1, 256) != count + 1) {
                fromError = "アラート一覧のメモリを確保できません。";
                success = false;
                break;
            }

            fromAlertIds[count] = alertId;
            this.readMarker(request, alertId, fromMarkers[count], fromTimeFrame);
            this.readMarkerWave(request, fromMarkers[count]);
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
            ZigZagElliotAlertHistoryMarker &fromMarkers[]) {
        return this.selectMarkerChanges(fromRequest.symbol, fromRequest.runId,
            fromRequest.startTime, fromRequest.endTime, fromRequest.entryOnly,
            fromRequest.sourceMode, fromRequest.sourceServer, fromRequest.knownTime,
            fromRequest.timeFrame, fromRequest.allRuns, fromRequest.refreshTime, fromRequest.previousKnownTime,
            fromRequest.previousMaxId, fromRequest.previousSchemaVersion, fromResult.resolvedRunId,
            fromMarkers, fromResult.readStart, fromResult.maxId, fromResult.schemaVersion, fromResult.error);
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
            datetime &fromReadStart, long &fromMaxId, long &fromSchemaVersion, string &fromError) {
        ArrayFree(fromMarkers);
        fromResolvedRunId = 0;
        fromReadStart = 0;
        fromMaxId = 0;
        fromSchemaVersion = -1;
        fromError = "";
        if (!this.isOpen(fromError)) {
            return false;
        }

        if (!DatabaseExecute(this.database.getHandle(), "BEGIN")) {
            this.databaseError("begin marker changes", fromError);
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

        long alertIds[];
        if (success) {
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
     * 同じSnapshotで保存IDの上限を取得する。後続コミットの追加を既読にしない。
     */
    bool readMarkerMaxId(long &fromMaxId, string &fromError) {
        int request = this.prepare("SELECT COALESCE(MAX(id),0) FROM zigzag_elliot_alerts", fromError);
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
     * 追加IDと既知時刻の進行で新たに見える行を調べる。M1は同一キーの旧行まで戻す。
     * Run等はここでは絞らず、安全側に範囲を広げてから通常の選択条件を適用する。
     */
    string getMarkerChangeStartSql() {
        string sql = "WITH changed AS (SELECT current_bar_time,market_signal_key FROM zigzag_elliot_alerts ";
        sql += "WHERE symbol_name=?1 AND time_frame=?2 AND (id>?3 ";
        sql += "OR (current_bar_time>?4 AND current_bar_time<=?5) OR (server_time>?4 AND server_time<=?5))) ";
        sql += "SELECT COALESCE(MIN(current_bar_time),-1) FROM (SELECT current_bar_time FROM changed ";
        sql += "UNION ALL SELECT a.current_bar_time FROM zigzag_elliot_alerts a ";
        sql += "WHERE ?2=1 AND a.symbol_name=?1 AND a.time_frame=?2 AND a.market_signal_key IN ";
        sql += "(SELECT market_signal_key FROM changed WHERE COALESCE(market_signal_key,'')<>''))";

        return sql;
    }

    /**
     * 遅れて追加された古い時刻やM1の置換元を、再読込範囲へ含める。
     */
    bool extendMarkerReadStart(const string fromSymbol, const ENUM_TIMEFRAMES fromTimeFrame,
            const long fromPreviousMaxId, const datetime fromPreviousKnownTime, const datetime fromKnownTime,
            datetime &fromReadStart, string &fromError) {
        int request = this.prepare(this.getMarkerChangeStartSql(), fromError);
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
     * 一覧のラベル用保存値を検証する。採用文字が欠損した補正を元分析で代用しない。
     */
    void readMarker(const int fromRequest, const long fromAlertId, ZigZagElliotAlertHistoryMarker &fromMarker,
            const ENUM_TIMEFRAMES fromTimeFrame) {
        ZeroMemory(fromMarker);
        for (int i = 0; i < ArraySize(fromMarker.waves); i++) {
            fromMarker.waves[i].clear();
        }

        fromMarker.alertId = fromAlertId;
        fromMarker.timeFrame = fromTimeFrame;
        fromMarker.correctionStatus = "UNRECORDED";

        if (!this.readTimeValue(fromRequest, 2, fromMarker.barTime)
                || !this.readTimeValue(fromRequest, 3, fromMarker.serverTime)
                || !this.readTimeValue(fromRequest, 4, fromMarker.jstTime)
                || !this.readTextValue(fromRequest, 5, fromMarker.side)
                || !this.readIntValue(fromRequest, 6, fromMarker.isEntry, true)
                || !this.readTextValue(fromRequest, 7, fromMarker.entryResult)
                || !this.readTextValue(fromRequest, 8, fromMarker.text)
                || !this.readDoubleValue(fromRequest, 9, fromMarker.price)
                || fromMarker.barTime <= 0 || fromMarker.serverTime <= 0
                || fromMarker.price <= 0 || fromMarker.price == EMPTY_VALUE
                || (fromMarker.side != "BUY" && fromMarker.side != "SELL")) {
            return;
        }

        if (DatabaseColumnType(fromRequest, 10) == DATABASE_FIELD_TYPE_NULL) {
            if (fromTimeFrame == PERIOD_H1) {
                fromMarker.correctionStatus = "NONE";
                fromMarker.correctionText = "補正なし・元分析採用";
                fromMarker.available = fromMarker.text != "";
                return;
            }

            fromMarker.correctionText = "補正情報未記録・元分析";
            if (fromMarker.text != "") {
                fromMarker.text += " [元分析]";
                fromMarker.available = true;
            }
            return;
        }

        string status = "";
        string selectedAnalysis = "";
        string selectedText = "";
        string originalDirection = "";
        string correctedDirection = "";
        int correctionTimeFrame = 0;
        if (!this.readTextValue(fromRequest, 10, status)
                || !this.readTextValue(fromRequest, 11, selectedText)
                || !this.readIntValue(fromRequest, 12, correctionTimeFrame)
                || !this.readTextValue(fromRequest, 13, originalDirection)
                || !this.readTextValue(fromRequest, 14, correctedDirection)
                || !this.readTextValue(fromRequest, 15, selectedAnalysis) || selectedText == "") {
            return;
        }

        if (status == "NONE" && selectedAnalysis == "ORIGINAL" && correctionTimeFrame == 0
                && originalDirection == "" && correctedDirection == "") {
            fromMarker.correctionText = "補正なし・元分析採用";
        } else if (status == "APPLIED" && selectedAnalysis == "CORRECTED"
                && this.isCorrectionTimeFrameValid(fromTimeFrame, correctionTimeFrame)
                && (originalDirection == "BUY" || originalDirection == "SELL")
                && originalDirection != correctedDirection && correctedDirection == fromMarker.side) {
            string frame = "H1";
            if (correctionTimeFrame == PERIOD_H4) {
                frame = "H4";
            } else if (correctionTimeFrame == PERIOD_D1) {
                frame = "D1";
            } else if (correctionTimeFrame == PERIOD_M15) {
                frame = "M15";
            }
            fromMarker.correctionText = frame + " " + originalDirection + "→" + correctedDirection;
        } else {
            return;
        }

        fromMarker.correctionStatus = status;
        fromMarker.text = selectedText;
        fromMarker.available = true;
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

        string fields[] = {"time_frame", "is_buy", "is_ema200_buy", "is_ema200_sell", "latest_elliot_label",
            "latest_sub_elliot_index", "latest_sub_elliot_label", "is_wave_confirmed"};
        fromSql = "SELECT sourceFrame.alert_id," + IntegerToString((int)fromCorrected) + " AS corrected";
        for (int i = 0; i < ArraySize(fields); i++) {
            fromSql += ",";
            if (StringFind(columns, "," + fields[i] + ",") >= 0) {
                fromSql += "sourceFrame." + fields[i];
            } else {
                fromSql += "NULL AS " + fields[i];
            }
        }

        string pointTable = "zigzag_elliot_alert_points";
        if (fromCorrected) {
            pointTable = "zigzag_elliot_alert_corrected_points";
        }
        string pointColumns = "";
        if (!this.tableColumns(pointTable, pointColumns, fromError)) {
            return false;
        }

        string originalWave = "NULL";
        if (StringFind(columns, ",id,") >= 0 && StringFind(columns, ",latest_elliot_label,") >= 0
                && StringFind(columns, ",latest_sub_elliot_index,") >= 0
                && StringFind(columns, ",latest_sub_elliot_label,") >= 0
                && StringFind(pointColumns, ",alert_timeframe_id,") >= 0
                && StringFind(pointColumns, ",is_latest,") >= 0
                && StringFind(pointColumns, ",is_original_elliot_available,") >= 0
                && StringFind(pointColumns, ",org_elliot_label,") >= 0
                && StringFind(pointColumns, ",elliot_label,") >= 0
                && StringFind(pointColumns, ",sub_elliot_index,") >= 0
                && StringFind(pointColumns, ",sub_elliot_label,") >= 0) {
            originalWave = "(SELECT CASE WHEN COUNT(*)=1 AND MAX(point.is_original_elliot_available)=1"
                + " AND MAX(point.elliot_label)=sourceFrame.latest_elliot_label"
                + " AND MAX(point.sub_elliot_index)=sourceFrame.latest_sub_elliot_index"
                + " AND MAX(point.sub_elliot_label)=sourceFrame.latest_sub_elliot_label"
                + " THEN MAX(point.org_elliot_label) ELSE NULL END FROM " + pointTable + " point"
                + " WHERE point.alert_timeframe_id=sourceFrame.id AND point.is_latest=1)";
        }
        fromSql += "," + originalWave + " AS original_wave FROM " + fromTable + " sourceFrame";

        return true;
    }

    /**
     * 選択した元または補正テーブルの一行だけから概要を読む。
     */
    void readMarkerWave(const int fromRequest, ZigZagElliotAlertHistoryMarker &fromMarker) {
        if (!fromMarker.available) {
            return;
        }

        int timeFrame = 0;
        if (!this.readIntValue(fromRequest, 16, timeFrame)) {
            return;
        }

        int frames[] = {PERIOD_MN1, PERIOD_W1, PERIOD_D1, PERIOD_H4, PERIOD_H1, PERIOD_M15, PERIOD_M5, PERIOD_M1};
        int index = -1;
        for (int i = 0; i < ArraySize(frames); i++) {
            if (frames[i] == timeFrame) {
                index = i;
                break;
            }
        }

        if (index < 0) {
            return;
        }

        if (fromMarker.waves[index].recorded) {
            fromMarker.waves[index].clear();
            fromMarker.waves[index].recorded = true;
            return;
        }

        fromMarker.waves[index].recorded = true;
        int flag = 0;
        if (this.readIntValue(fromRequest, 17, flag, true)) {
            fromMarker.waves[index].direction = "S";
            if (flag == 1) {
                fromMarker.waves[index].direction = "B";
            }
        }
        int emaBuy = 0;
        int emaSell = 0;
        if (timeFrame != PERIOD_MN1 && this.readIntValue(fromRequest, 18, emaBuy, true)
                && this.readIntValue(fromRequest, 19, emaSell, true)) {
            if (emaBuy == 1 && emaSell == 0) {
                fromMarker.waves[index].emaDirection = "B";
            } else if (emaBuy == 0 && emaSell == 1) {
                fromMarker.waves[index].emaDirection = "S";
            }
        }
        this.readTextValue(fromRequest, 20, fromMarker.waves[index].wave);
        this.readTextValue(fromRequest, 24, fromMarker.waves[index].originalWave);
        int subIndex = 0;
        if (this.readIntValue(fromRequest, 21, subIndex) && subIndex > 0) {
            this.readTextValue(fromRequest, 22, fromMarker.waves[index].subWave);
        }
        if (this.readIntValue(fromRequest, 23, flag, true)) {
            fromMarker.waves[index].state = "未";
            if (flag == 1) {
                fromMarker.waves[index].state = "確";
            }
        }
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
        return DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_INTEGER
            && DatabaseColumnLong(fromRequest, fromColumn, fromValue);
    }

    /**
     * 32bit整数と状態フラグの範囲を検証する。
     */
    bool readIntValue(const int fromRequest, const int fromColumn, int &fromValue, const bool fromFlag = false) {
        long value = 0;
        if (!this.readLongValue(fromRequest, fromColumn, value) || value < -2147483648 || value > 2147483647) {
            return false;
        }

        if (fromFlag && value != 0 && value != 1) {
            return false;
        }

        fromValue = (int)value;

        return true;
    }

    /**
     * 保存された整数日時を読み取る。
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
     * NULLや非有限値を価格の0へ変換しない。
     */
    bool readDoubleValue(const int fromRequest, const int fromColumn, double &fromValue) {
        ENUM_DATABASE_FIELD_TYPE fieldType = DatabaseColumnType(fromRequest, fromColumn);

        return (fieldType == DATABASE_FIELD_TYPE_INTEGER || fieldType == DATABASE_FIELD_TYPE_FLOAT)
            && DatabaseColumnDouble(fromRequest, fromColumn, fromValue) && MathIsValidNumber(fromValue);
    }

    /**
     * TEXTを型変換で補完せず読み取る。
     */
    bool readTextValue(const int fromRequest, const int fromColumn, string &fromValue) {
        return DatabaseColumnType(fromRequest, fromColumn) == DATABASE_FIELD_TYPE_TEXT
            && DatabaseColumnText(fromRequest, fromColumn, fromValue);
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
        string priceMovementColumns = "," + this.getPriceMovementColumns() + ",";
        bool hasPriceMovementColumns = true;
        if (fromAllowLegacyTimeFrame) {
            string movementColumns[];
            int movementColumnCount = StringSplit(this.getPriceMovementColumns(), ',', movementColumns);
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
        if (!this.projection("zigzag_elliot_alerts", this.getAlertColumns(), "", false, columns, reason, fromError)) {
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
        if (success && (!hasRow || !this.readAlert(request, fromSnapshot.alert))) {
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

        if (!this.projection("zigzag_elliot_alert_runs", this.getRunColumns(), "", false, columns, reason, fromError)) {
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
        if (success && (!hasRow || !this.readRun(request, fromSnapshot.run))) {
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
        if (!this.projection(frameTable, this.getTimeFrameColumns(), "", true, frameProjection, fromReason, fromError)
                || !this.projection(pointTable, this.getPointColumns(), "p.", false, pointProjection, fromReason, fromError)) {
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
            if (!this.readTimeFrame(request, entity)) {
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
            if (!this.readPoint(request, entity)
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
     * M1は8足、M5は7足、M15は6足、H1は5足の所属・最新点・SL基準点を検証する。
     */
    bool validateAnalysis(ZigZagElliotAlertEntity &fromAlert,
                          ZigZagElliotAlertTimeFrameEntity &fromTimeFrames[], ZigZagElliotAlertPointEntity &fromPoints[],
                          const datetime fromReferenceTime, const double fromReferenceRate,
                          const bool fromCheckReferenceRate, string &fromReason) {
        int frames[] = {49153, 32769, 16408, 16388, 16385, 15, 5, 1};
        string labels[] = {"MN1", "W1", "D1", "H4", "H1", "M15", "M5", "M1"};
        int frameCount = 7;
        if (fromAlert.timeFrame == PERIOD_M1) {
            frameCount = 8;
        }
        if (fromAlert.timeFrame == PERIOD_M15) {
            frameCount = 6;
        }
        if (fromAlert.timeFrame == PERIOD_H1) {
            frameCount = 5;
        }

        if (ArraySize(fromTimeFrames) != frameCount) {
            fromReason = "MN1から現在足までの時間足が揃っていません。";
            return false;
        }

        int pointIndex = 0;
        int references = 0;
        for (int i = 0; i < frameCount; i++) {
            ZigZagElliotAlertTimeFrameEntity frame = fromTimeFrames[i];
            string direction = "SELL";
            if (frame.isBuy == 1) {
                direction = "BUY";
            }
            if (frame.id <= 0 || frame.alertId != fromAlert.id || frame.timeFrame != frames[i]
                    || frame.timeFrameText != labels[i] || frame.timeFrameOrder != i
                    || frame.isCurrentTimeFrame != (int)(i == frameCount - 1) || frame.buySellLabel != direction
                    || (i == frameCount - 1 && direction != fromAlert.side) || frame.pointCount <= 0) {
                fromReason = "時間足の識別子・方向・ポイント数が不整合です。";
                return false;
            }

            for (int j = 0; j < i; j++) {
                if (frame.id == fromTimeFrames[j].id) {
                    fromReason = "時間足の識別子が重複しています。";
                    return false;
                }
            }

            int latestCount = 0;
            for (int j = 0; j < frame.pointCount; j++) {
                if (pointIndex >= ArraySize(fromPoints)) {
                    fromReason = "波動ポイントが不足しています。";
                    return false;
                }

                ZigZagElliotAlertPointEntity point = fromPoints[pointIndex];
                if (point.id <= 0 || point.alertTimeFrameId != frame.id || point.timeFrame != frame.timeFrame
                        || point.pointOrder != j || point.barTime <= 0 || point.rate <= 0) {
                    fromReason = "波動ポイントの所属・順序・日時・価格が不整合です。";
                    return false;
                }

                for (int k = 0; k < pointIndex; k++) {
                    if (point.id == fromPoints[k].id) {
                        fromReason = "波動ポイントの識別子が重複しています。";
                        return false;
                    }
                }

                if (point.isLatest == 1) {
                    latestCount++;
                    if (j != frame.pointCount - 1 || point.elliotIndex != frame.latestElliotIndex
                            || point.elliotLabel != frame.latestElliotLabel
                            || point.subElliotIndex != frame.latestSubElliotIndex
                            || point.subElliotLabel != frame.latestSubElliotLabel) {
                        fromReason = "最新ポイントと時間足の波動情報が一致しません。";
                        return false;
                    }
                }

                if (point.isSignalReference == 1) {
                    references++;
                    if (i != frameCount - 1 || point.barTime != fromReferenceTime
                            || (fromCheckReferenceRate && !this.samePrice(point.rate, fromReferenceRate))) {
                        fromReason = "損切り基準ポイントが保存値と一致しません。";
                        return false;
                    }
                }

                pointIndex++;
            }

            if (latestCount != 1) {
                fromReason = "最新ポイントを一意に特定できません。";
                return false;
            }
        }

        if (pointIndex != ArraySize(fromPoints) || references != 1) {
            fromReason = "波動ポイント件数または損切り基準点の数が不整合です。";
            return false;
        }

        return true;
    }

    /**
     * 保存価格を倍精度の誤差範囲で比較する。
     */
    bool samePrice(const double fromLeft, const double fromRight) {
        return MathAbs(fromLeft - fromRight) <= MathMax(1.0e-10, MathMax(MathAbs(fromLeft), MathAbs(fromRight)) * 1.0e-12);
    }

    /**
     * 現在足ごとに許可した上位の片足かを確認する。
     */
    bool isCorrectionTimeFrameValid(const int fromCurrentTimeFrame, const int fromCorrectionTimeFrame) {
        if (fromCurrentTimeFrame == PERIOD_H1 || fromCurrentTimeFrame == PERIOD_M15) {
            return fromCorrectionTimeFrame == PERIOD_D1 || fromCorrectionTimeFrame == PERIOD_H4
                || (fromCurrentTimeFrame == PERIOD_M15 && fromCorrectionTimeFrame == PERIOD_H1);
        }

        return (fromCurrentTimeFrame == PERIOD_M5 || fromCurrentTimeFrame == PERIOD_M1)
            && (fromCorrectionTimeFrame == PERIOD_D1 || fromCorrectionTimeFrame == PERIOD_H4 || fromCorrectionTimeFrame == PERIOD_H1
                || fromCorrectionTimeFrame == PERIOD_M15);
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
        if (!this.projection("zigzag_elliot_alert_corrections", this.getCorrectionColumns(), "", false,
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
            if (!this.readCorrection(request, fromSnapshot.correction)) {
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
     * 補正の状態・方向・SLと元Alertの対応を確認する。
     */
    bool validateCorrection(ZigZagElliotAlertHistorySnapshot &fromSnapshot) {
        ZigZagElliotAlertCorrectionEntity correction = fromSnapshot.correction;
        ZigZagElliotAlertEntity alert = fromSnapshot.alert;
        if ((correction.correctionStatus != "APPLIED" && correction.correctionStatus != "NONE")
                || correction.alertId != alert.id || correction.comparisonHash == ""
                || correction.originalAnalysisText == "" || correction.selectedAlertText == ""
                || correction.selectedWaveSummaryText == "" || correction.createdAt <= 0
                || correction.selectedCurrentElliotLabel != alert.currentElliotLabel
                || !this.samePrice(correction.referencePrice, alert.referencePrice)
                || !this.samePrice(correction.originalLc5, alert.stopLoss) || correction.selectedRiskPips < 0
                || correction.isSelectedStopLossAvailable != (int)(correction.referencePrice > 0 && correction.selectedStopLoss > 0)
                || (correction.isSelectedStopLossAvailable == 0 && correction.selectedRiskPips != 0)) {
            fromSnapshot.correctionReason = "元アラートと補正の状態・価格・波動情報が不整合です。";
            return false;
        }

        if (correction.correctionStatus == "NONE") {
            if (correction.selectedAnalysis != "ORIGINAL" || correction.correctionTimeFrame != 0
                    || correction.originalDirection != "" || correction.correctedDirection != ""
                    || correction.correctedReferencePointTime != 0 || correction.correctedAnalysisText != ""
                    || correction.correctedElliotCsvText != "" || correction.correctedLc0 != 0
                    || correction.correctedLc5 != 0 || correction.correctedLc10 != 0 || correction.correctedLc15 != 0
                    || correction.correctedLossCutDiffPips != 0 || correction.correctedLossCutDiffJpy != 0
                    || !this.samePrice(correction.selectedStopLoss, correction.originalLc5)
                    || !this.samePrice(correction.selectedRiskPips, alert.riskPips)) {
                fromSnapshot.correctionReason = "補正なしの記録に補正後の値が混在しています。";
                return false;
            }

            return true;
        }

        if (correction.selectedAnalysis != "CORRECTED"
                || !this.isCorrectionTimeFrameValid(alert.timeFrame, correction.correctionTimeFrame)
                || (correction.originalDirection != "BUY" && correction.originalDirection != "SELL")
                || correction.originalDirection == correction.correctedDirection || correction.correctedDirection != alert.side
                || !this.samePrice(correction.selectedStopLoss, correction.correctedLc5)
                || correction.correctedReferencePointTime <= 0 || correction.correctedAnalysisText == ""
                || correction.correctedElliotCsvText == "") {
            fromSnapshot.correctionReason = "補正した時間足・方向・採用損切りが不整合です。";
            return false;
        }

        return true;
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
            fromSnapshot.originalAvailable = this.validateAnalysis(fromSnapshot.alert, fromSnapshot.originalTimeFrames,
                fromSnapshot.originalPoints, fromSnapshot.alert.signalReferencePointTime, 0, false, fromSnapshot.originalReason);
        }

        if (!this.loadCorrection(fromSnapshot, fromError)) {
            return false;
        }

        if (fromSnapshot.correctionStatus != "UNRECORDED" && fromSnapshot.correctionStatus != "INCOMPLETE") {
            if (!this.validateCorrection(fromSnapshot)) {
                fromSnapshot.correctionStatus = "INCOMPLETE";
            } else {
                if (fromSnapshot.originalAvailable
                        && !this.validateAnalysis(fromSnapshot.alert, fromSnapshot.originalTimeFrames,
                            fromSnapshot.originalPoints, fromSnapshot.alert.signalReferencePointTime,
                            fromSnapshot.correction.originalLc0, true, fromSnapshot.originalReason)) {
                    fromSnapshot.originalAvailable = false;
                    fromSnapshot.correctionStatus = "INCOMPLETE";
                    fromSnapshot.correctionReason = "補正前: " + fromSnapshot.originalReason;
                }
                if (fromSnapshot.correctionStatus == "INCOMPLETE") {
                    ArrayFree(fromSnapshot.originalTimeFrames);
                    ArrayFree(fromSnapshot.originalPoints);
                    return true;
                }

                if (!this.loadAnalysis(fromAlertId, true, fromSnapshot.correctedTimeFrames, fromSnapshot.correctedPoints,
                        fromSnapshot.correctionReason, fromError)) {
                    return false;
                }

                if (fromSnapshot.correctionReason != "") {
                    fromSnapshot.correctionStatus = "INCOMPLETE";
                } else if (fromSnapshot.correctionStatus == "NONE") {
                    if (fromSnapshot.originalAvailable
                            && fromSnapshot.originalTimeFrames[ArraySize(fromSnapshot.originalTimeFrames) - 1].latestElliotLabel
                                != fromSnapshot.correction.selectedCurrentElliotLabel) {
                        fromSnapshot.correctionStatus = "INCOMPLETE";
                        fromSnapshot.correctionReason = "採用した現在足の波動ラベルが元分析と一致しません。";
                    } else if (ArraySize(fromSnapshot.correctedTimeFrames) > 0 || ArraySize(fromSnapshot.correctedPoints) > 0) {
                        fromSnapshot.correctionStatus = "INCOMPLETE";
                        fromSnapshot.correctionReason = "補正なしの記録に補正後の分析が混在しています。";
                    }
                } else {
                    this.validateComparison(fromSnapshot);
                }
            }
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
     * 元分析と補正分析を検証し、現在足ごとの指定片足だけの方向変更を確認する。
     */
    void validateComparison(ZigZagElliotAlertHistorySnapshot &fromSnapshot) {
        fromSnapshot.correctionStatus = "INCOMPLETE";

        if (!fromSnapshot.originalAvailable) {
            fromSnapshot.correctionReason = "補正前: " + fromSnapshot.originalReason;
            return;
        }

        string reason = "";
        if (!this.validateAnalysis(fromSnapshot.alert, fromSnapshot.originalTimeFrames, fromSnapshot.originalPoints,
                fromSnapshot.alert.signalReferencePointTime, fromSnapshot.correction.originalLc0, true, reason)) {
            fromSnapshot.originalAvailable = false;
            fromSnapshot.originalReason = reason;
            fromSnapshot.correctionReason = "補正前: " + reason;
            return;
        }

        if (!this.validateAnalysis(fromSnapshot.alert, fromSnapshot.correctedTimeFrames, fromSnapshot.correctedPoints,
                fromSnapshot.correction.correctedReferencePointTime, fromSnapshot.correction.correctedLc0, true, reason)) {
            fromSnapshot.correctionReason = "補正後: " + reason;
            return;
        }

        int frameCount = ArraySize(fromSnapshot.originalTimeFrames);
        for (int i = 0; i < frameCount; i++) {
            ZigZagElliotAlertTimeFrameEntity original = fromSnapshot.originalTimeFrames[i];
            ZigZagElliotAlertTimeFrameEntity corrected = fromSnapshot.correctedTimeFrames[i];
            bool valid = original.isBuy == corrected.isBuy;
            if (original.timeFrame == fromSnapshot.correction.correctionTimeFrame) {
                valid = original.buySellLabel == fromSnapshot.correction.originalDirection
                    && corrected.buySellLabel == fromSnapshot.correction.correctedDirection;
            } else if ((this.isCorrectionTimeFrameValid(fromSnapshot.alert.timeFrame, original.timeFrame)
                        && !(fromSnapshot.alert.timeFrame == PERIOD_M5 && original.timeFrame == PERIOD_D1))
                    || (fromSnapshot.alert.timeFrame == PERIOD_M1 && original.timeFrame == PERIOD_M5)
                    || (fromSnapshot.alert.timeFrame == PERIOD_M15 && original.timeFrame == PERIOD_H1)) {
                valid = valid && original.buySellLabel == fromSnapshot.alert.side;
            }
            if (!valid) {
                fromSnapshot.correctionReason = "指定した補正足以外にも方向変更があります。";
                return;
            }
        }

        if (fromSnapshot.correctedTimeFrames[frameCount - 1].latestElliotLabel != fromSnapshot.correction.selectedCurrentElliotLabel) {
            fromSnapshot.correctionReason = "採用した現在足の波動ラベルが一致しません。";
            return;
        }

        fromSnapshot.correctionStatus = "APPLIED";
    }

    /**
     * Alertの読取列を固定順で取得する。
     */
    string getAlertColumns() {
        return "id,run_id,server_time,server_time_text,jst_time,jst_time_text,current_bar_time,current_bar_time_text,signal_reference_point_time,signal_reference_point_time_text,symbol_name,time_frame,time_frame_text,side,is_alert,is_entry,entry_result,signal_count,entry_count,is_entry_evaluated,current_elliot_label,reference_price,is_stop_loss_available,stop_loss,risk_pips,spread_pips,alert_title,alert_text,wave_summary_text";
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

    /**
     * Alertの列型と値を確認して読み取る。
     */
    bool readAlert(const int fromRequest, ZigZagElliotAlertEntity &fromEntity) {
        ZeroMemory(fromEntity);

        return this.readLongValue(fromRequest, 0, fromEntity.id)
            && this.readLongValue(fromRequest, 1, fromEntity.runId)
            && this.readTimeValue(fromRequest, 2, fromEntity.serverTime)
            && this.readTextValue(fromRequest, 3, fromEntity.serverTimeText)
            && this.readTimeValue(fromRequest, 4, fromEntity.jstTime)
            && this.readTextValue(fromRequest, 5, fromEntity.jstTimeText)
            && this.readTimeValue(fromRequest, 6, fromEntity.currentBarTime)
            && this.readTextValue(fromRequest, 7, fromEntity.currentBarTimeText)
            && this.readTimeValue(fromRequest, 8, fromEntity.signalReferencePointTime)
            && this.readTextValue(fromRequest, 9, fromEntity.signalReferencePointTimeText)
            && this.readTextValue(fromRequest, 10, fromEntity.symbolName)
            && this.readIntValue(fromRequest, 11, fromEntity.timeFrame)
            && this.readTextValue(fromRequest, 12, fromEntity.timeFrameText)
            && this.readTextValue(fromRequest, 13, fromEntity.side)
            && this.readIntValue(fromRequest, 14, fromEntity.isAlert, true)
            && this.readIntValue(fromRequest, 15, fromEntity.isEntry, true)
            && this.readTextValue(fromRequest, 16, fromEntity.entryResult)
            && this.readIntValue(fromRequest, 17, fromEntity.signalCount)
            && this.readIntValue(fromRequest, 18, fromEntity.entryCount)
            && this.readIntValue(fromRequest, 19, fromEntity.isEntryEvaluated, true)
            && this.readTextValue(fromRequest, 20, fromEntity.currentElliotLabel)
            && this.readDoubleValue(fromRequest, 21, fromEntity.referencePrice)
            && this.readIntValue(fromRequest, 22, fromEntity.isStopLossAvailable, true)
            && this.readDoubleValue(fromRequest, 23, fromEntity.stopLoss)
            && this.readDoubleValue(fromRequest, 24, fromEntity.riskPips)
            && this.readDoubleValue(fromRequest, 25, fromEntity.spreadPips)
            && this.readTextValue(fromRequest, 26, fromEntity.alertTitle)
            && this.readTextValue(fromRequest, 27, fromEntity.alertText)
            && this.readTextValue(fromRequest, 28, fromEntity.waveSummaryText);
    }

    /**
     * Runの読取列を固定順で取得する。
     */
    string getRunColumns() {
        return "id,run_uid,schema_version,source_mode,source,source_server,program_name,program_version,strategy,strategy_version,input_text,started_at,started_at_text";
    }

    /**
     * Runの列型と値を確認して読み取る。
     */
    bool readRun(const int fromRequest, ZigZagElliotAlertRunEntity &fromEntity) {
        ZeroMemory(fromEntity);

        return this.readLongValue(fromRequest, 0, fromEntity.id)
            && this.readTextValue(fromRequest, 1, fromEntity.runUid)
            && this.readIntValue(fromRequest, 2, fromEntity.schemaVersion)
            && this.readTextValue(fromRequest, 3, fromEntity.sourceMode)
            && this.readTextValue(fromRequest, 4, fromEntity.source)
            && this.readTextValue(fromRequest, 5, fromEntity.sourceServer)
            && this.readTextValue(fromRequest, 6, fromEntity.programName)
            && this.readTextValue(fromRequest, 7, fromEntity.programVersion)
            && this.readTextValue(fromRequest, 8, fromEntity.strategy)
            && this.readTextValue(fromRequest, 9, fromEntity.strategyVersion)
            && this.readTextValue(fromRequest, 10, fromEntity.inputText)
            && this.readTimeValue(fromRequest, 11, fromEntity.startedAt)
            && this.readTextValue(fromRequest, 12, fromEntity.startedAtText);
    }

    /**
     * Correctionの読取列を固定順で取得する。
     */
    string getCorrectionColumns() {
        return "alert_id,correction_status,correction_time_frame,original_direction,corrected_direction,selected_analysis,selected_alert_text,selected_current_elliot_label,selected_wave_summary_text,reference_price,is_selected_stop_loss_available,selected_stop_loss,selected_risk_pips,original_lc0,original_lc5,original_lc10,original_lc15,original_loss_cut_diff_pips,original_loss_cut_diff_jpy,corrected_lc0,corrected_lc5,corrected_lc10,corrected_lc15,corrected_loss_cut_diff_pips,corrected_loss_cut_diff_jpy,corrected_reference_point_time,original_analysis_text,corrected_analysis_text,corrected_elliot_csv_text,comparison_hash,created_at,created_at_text";
    }

    /**
     * Correctionの列型と値を確認して読み取る。
     */
    bool readCorrection(const int fromRequest, ZigZagElliotAlertCorrectionEntity &fromEntity) {
        ZeroMemory(fromEntity);

        return this.readLongValue(fromRequest, 0, fromEntity.alertId)
            && this.readTextValue(fromRequest, 1, fromEntity.correctionStatus)
            && this.readIntValue(fromRequest, 2, fromEntity.correctionTimeFrame)
            && this.readTextValue(fromRequest, 3, fromEntity.originalDirection)
            && this.readTextValue(fromRequest, 4, fromEntity.correctedDirection)
            && this.readTextValue(fromRequest, 5, fromEntity.selectedAnalysis)
            && this.readTextValue(fromRequest, 6, fromEntity.selectedAlertText)
            && this.readTextValue(fromRequest, 7, fromEntity.selectedCurrentElliotLabel)
            && this.readTextValue(fromRequest, 8, fromEntity.selectedWaveSummaryText)
            && this.readDoubleValue(fromRequest, 9, fromEntity.referencePrice)
            && this.readIntValue(fromRequest, 10, fromEntity.isSelectedStopLossAvailable, true)
            && this.readDoubleValue(fromRequest, 11, fromEntity.selectedStopLoss)
            && this.readDoubleValue(fromRequest, 12, fromEntity.selectedRiskPips)
            && this.readDoubleValue(fromRequest, 13, fromEntity.originalLc0)
            && this.readDoubleValue(fromRequest, 14, fromEntity.originalLc5)
            && this.readDoubleValue(fromRequest, 15, fromEntity.originalLc10)
            && this.readDoubleValue(fromRequest, 16, fromEntity.originalLc15)
            && this.readDoubleValue(fromRequest, 17, fromEntity.originalLossCutDiffPips)
            && this.readDoubleValue(fromRequest, 18, fromEntity.originalLossCutDiffJpy)
            && this.readDoubleValue(fromRequest, 19, fromEntity.correctedLc0)
            && this.readDoubleValue(fromRequest, 20, fromEntity.correctedLc5)
            && this.readDoubleValue(fromRequest, 21, fromEntity.correctedLc10)
            && this.readDoubleValue(fromRequest, 22, fromEntity.correctedLc15)
            && this.readDoubleValue(fromRequest, 23, fromEntity.correctedLossCutDiffPips)
            && this.readDoubleValue(fromRequest, 24, fromEntity.correctedLossCutDiffJpy)
            && this.readTimeValue(fromRequest, 25, fromEntity.correctedReferencePointTime)
            && this.readTextValue(fromRequest, 26, fromEntity.originalAnalysisText)
            && this.readTextValue(fromRequest, 27, fromEntity.correctedAnalysisText)
            && this.readTextValue(fromRequest, 28, fromEntity.correctedElliotCsvText)
            && this.readTextValue(fromRequest, 29, fromEntity.comparisonHash)
            && this.readTimeValue(fromRequest, 30, fromEntity.createdAt)
            && this.readTextValue(fromRequest, 31, fromEntity.createdAtText);
    }

    /**
     * 値動きの読取列を固定順で取得する。
     *
     * @return 有効性・判定値・根拠時刻の8列。
     */
    string getPriceMovementColumns() {
        return "is_price_movement_valid,price_movement_level,price_movement_average_range_pips,"
            + "price_movement_reference_atr_pips,price_movement_activity_ratio,is_price_movement_spread_valid,"
            + "price_movement_range_spread_ratio,price_movement_reference_bar_time";
    }

    /**
     * TimeFrameの読取列を固定順で取得する。
     */
    string getTimeFrameColumns() {
        return "id,alert_id,time_frame,time_frame_text,time_frame_order,is_current_time_frame,is_buy,buy_sell_label,wave_count,latest_wave_index,is_wave_confirmed,is_wave_motive,is_wave_uptrend,wave_trend_label,previous_last_elliot_label,point_count,latest_elliot_index,latest_elliot_label,latest_sub_elliot_index,latest_sub_elliot_label,previous_open,previous_high,previous_low,previous_close,current_open,current_high,current_low,current_close,is_fibo_expansion_available,fe618_price,fe1000_price,fe1272_price,fe1618_price,fe2000_price,distance_to_fe2000_pips,oscillator_count,is_oscillator_buy,stochastic_short_count,stochastic_middle_count,stochastic_long_count,gmma_trend_count,gmma_cross_count,ema200_shift1,is_ema200_buy,is_ema200_sell," + this.getPriceMovementColumns()
            + ",parent_info_status,parent_wave_index,parent_wave_label,parent_is_uptrend,parent_pips_diff"
            + ",parent_ratio_status,parent_ratio_type,parent_ratio,parent_start_time,parent_end_time,parent_start_rate,parent_end_rate";
    }

    /**
     * TimeFrameの列型と値を確認して読み取る。
     */
    bool readTimeFrame(const int fromRequest, ZigZagElliotAlertTimeFrameEntity &fromEntity) {
        ZeroMemory(fromEntity);

        bool isTimeFrameValid = this.readLongValue(fromRequest, 0, fromEntity.id)
            && this.readLongValue(fromRequest, 1, fromEntity.alertId)
            && this.readIntValue(fromRequest, 2, fromEntity.timeFrame)
            && this.readTextValue(fromRequest, 3, fromEntity.timeFrameText)
            && this.readIntValue(fromRequest, 4, fromEntity.timeFrameOrder)
            && this.readIntValue(fromRequest, 5, fromEntity.isCurrentTimeFrame, true)
            && this.readIntValue(fromRequest, 6, fromEntity.isBuy, true)
            && this.readTextValue(fromRequest, 7, fromEntity.buySellLabel)
            && this.readIntValue(fromRequest, 8, fromEntity.waveCount)
            && this.readIntValue(fromRequest, 9, fromEntity.latestWaveIndex)
            && this.readIntValue(fromRequest, 10, fromEntity.isWaveConfirmed, true)
            && this.readIntValue(fromRequest, 11, fromEntity.isWaveMotive, true)
            && this.readIntValue(fromRequest, 12, fromEntity.isWaveUptrend, true)
            && this.readTextValue(fromRequest, 13, fromEntity.waveTrendLabel)
            && this.readTextValue(fromRequest, 14, fromEntity.previousLastElliotLabel)
            && this.readIntValue(fromRequest, 15, fromEntity.pointCount)
            && this.readIntValue(fromRequest, 16, fromEntity.latestElliotIndex)
            && this.readTextValue(fromRequest, 17, fromEntity.latestElliotLabel)
            && this.readIntValue(fromRequest, 18, fromEntity.latestSubElliotIndex)
            && this.readTextValue(fromRequest, 19, fromEntity.latestSubElliotLabel)
            && this.readDoubleValue(fromRequest, 20, fromEntity.previousOpen)
            && this.readDoubleValue(fromRequest, 21, fromEntity.previousHigh)
            && this.readDoubleValue(fromRequest, 22, fromEntity.previousLow)
            && this.readDoubleValue(fromRequest, 23, fromEntity.previousClose)
            && this.readDoubleValue(fromRequest, 24, fromEntity.currentOpen)
            && this.readDoubleValue(fromRequest, 25, fromEntity.currentHigh)
            && this.readDoubleValue(fromRequest, 26, fromEntity.currentLow)
            && this.readDoubleValue(fromRequest, 27, fromEntity.currentClose)
            && this.readIntValue(fromRequest, 28, fromEntity.isFiboExpansionAvailable, true)
            && this.readDoubleValue(fromRequest, 29, fromEntity.fe618Price)
            && this.readDoubleValue(fromRequest, 30, fromEntity.fe1000Price)
            && this.readDoubleValue(fromRequest, 31, fromEntity.fe1272Price)
            && this.readDoubleValue(fromRequest, 32, fromEntity.fe1618Price)
            && this.readDoubleValue(fromRequest, 33, fromEntity.fe2000Price)
            && this.readDoubleValue(fromRequest, 34, fromEntity.distanceToFe2000Pips)
            && this.readIntValue(fromRequest, 35, fromEntity.oscillatorCount)
            && this.readIntValue(fromRequest, 36, fromEntity.isOscillatorBuy, true)
            && this.readIntValue(fromRequest, 37, fromEntity.stochasticShortCount)
            && this.readIntValue(fromRequest, 38, fromEntity.stochasticMiddleCount)
            && this.readIntValue(fromRequest, 39, fromEntity.stochasticLongCount)
            && this.readIntValue(fromRequest, 40, fromEntity.gmmaTrendCount)
            && this.readIntValue(fromRequest, 41, fromEntity.gmmaCrossCount)
            && this.readDoubleValue(fromRequest, 42, fromEntity.ema200Shift1)
            && this.readIntValue(fromRequest, 43, fromEntity.isEma200Buy, true)
            && this.readIntValue(fromRequest, 44, fromEntity.isEma200Sell, true);
        if (!isTimeFrameValid) {
            return false;
        }

        this.readPriceMovement(fromRequest, fromEntity);
        this.readParentWave(fromRequest, fromEntity);

        return true;
    }

    /**
     * 保存した親波だけを復元する。旧行のNULLは未記録とし、不正な親情報は他の列に影響させない。
     */
    void readParentWave(const int fromRequest, ZigZagElliotAlertTimeFrameEntity &fromEntity) {
        string status = "";
        if (!this.readTextValue(fromRequest, 53, status)) {
            return;
        }

        if (status == "NOT_APPLICABLE" || status == "UNAVAILABLE") {
            fromEntity.parentInfoStatus = status;

            return;
        }

        fromEntity.parentInfoStatus = "UNAVAILABLE";
        if (status != "AVAILABLE" || fromEntity.latestSubElliotLabel == ""
                || !this.readIntValue(fromRequest, 54, fromEntity.parentWaveIndex)
                || fromEntity.parentWaveIndex < 1 || fromEntity.parentWaveIndex != fromEntity.latestElliotIndex
                || !this.readTextValue(fromRequest, 55, fromEntity.parentWaveLabel) || fromEntity.parentWaveLabel == ""
                || !this.readIntValue(fromRequest, 56, fromEntity.parentIsUptrend)
                || fromEntity.parentIsUptrend < -1 || fromEntity.parentIsUptrend > 1
                || !this.readDoubleValue(fromRequest, 57, fromEntity.parentPipsDiff) || fromEntity.parentPipsDiff < 0.0
                || !this.readTimeValue(fromRequest, 61, fromEntity.parentStartTime) || fromEntity.parentStartTime <= 0
                || !this.readTimeValue(fromRequest, 62, fromEntity.parentEndTime)
                || fromEntity.parentEndTime <= fromEntity.parentStartTime
                || !this.readDoubleValue(fromRequest, 63, fromEntity.parentStartRate) || fromEntity.parentStartRate <= 0.0
                || !this.readDoubleValue(fromRequest, 64, fromEntity.parentEndRate) || fromEntity.parentEndRate <= 0.0) {
            return;
        }

        fromEntity.parentInfoStatus = "AVAILABLE";
        if (fromEntity.parentWaveIndex == 1) {
            fromEntity.parentRatioStatus = "NOT_APPLICABLE";

            return;
        }

        // 比率の基準区間がない場合でも親波自体の値幅は表示できる。
        fromEntity.parentRatioStatus = "UNAVAILABLE";
        string expectedType = "FE";
        if (fromEntity.parentWaveIndex % 2 == 0) {
            expectedType = "F";
        }

        string ratioStatus = "";
        if (this.readTextValue(fromRequest, 58, ratioStatus) && ratioStatus == "AVAILABLE"
                && this.readTextValue(fromRequest, 59, fromEntity.parentRatioType)
                && fromEntity.parentRatioType == expectedType
                && this.readDoubleValue(fromRequest, 60, fromEntity.parentRatio) && fromEntity.parentRatio >= 0.0) {
            fromEntity.parentRatioStatus = "AVAILABLE";
        }
    }

    /**
     * 初期化済みTimeFrameへ有効な値動きだけを復元する。
     * 値動きの未保存・不正値で既存の波動履歴を破棄しない。
     *
     * @param fromRequest 時間足別SELECTのリクエスト。
     * @param fromEntity 値動きが未知状態に初期化された時間足別分析。
     */
    void readPriceMovement(const int fromRequest, ZigZagElliotAlertTimeFrameEntity &fromEntity) {
        int isValid = 0;
        int level = 0;
        double averageRangePips = 0.0;
        double referenceAtrPips = 0.0;
        double activityRatio = 0.0;
        long referenceBarTime = 0;
        if (!this.readIntValue(fromRequest, 45, isValid, true) || isValid != 1
                || !this.readIntValue(fromRequest, 46, level)
                || level < PRICE_MOVEMENT_CALM || level > PRICE_MOVEMENT_ACTIVE
                || !this.readDoubleValue(fromRequest, 47, averageRangePips)
                || averageRangePips < 0.0 || averageRangePips == EMPTY_VALUE
                || !this.readDoubleValue(fromRequest, 48, referenceAtrPips)
                || referenceAtrPips <= 0.0 || referenceAtrPips == EMPTY_VALUE
                || !this.readDoubleValue(fromRequest, 49, activityRatio)
                || activityRatio < 0.0 || activityRatio == EMPTY_VALUE
                || !this.readLongValue(fromRequest, 52, referenceBarTime) || referenceBarTime <= 0) {
            return;
        }

        fromEntity.isPriceMovementValid = 1;
        fromEntity.priceMovementLevel = level;
        fromEntity.priceMovementAverageRangePips = averageRangePips;
        fromEntity.priceMovementReferenceAtrPips = referenceAtrPips;
        fromEntity.priceMovementActivityRatio = activityRatio;
        fromEntity.priceMovementReferenceBarTime = referenceBarTime;

        // スプレッド比較の取得可否は、値幅とATRの判定結果から独立して扱う。
        int isSpreadValid = 0;
        double rangeSpreadRatio = 0.0;
        if (this.readIntValue(fromRequest, 50, isSpreadValid, true) && isSpreadValid == 1
                && this.readDoubleValue(fromRequest, 51, rangeSpreadRatio)
                && rangeSpreadRatio >= 0.0 && rangeSpreadRatio != EMPTY_VALUE) {
            fromEntity.isPriceMovementSpreadValid = 1;
            fromEntity.priceMovementRangeSpreadRatio = rangeSpreadRatio;
        }
    }

    /**
     * Pointの読取列を固定順で取得する。
     */
    string getPointColumns() {
        return "id,alert_timeframe_id,point_order,is_latest,is_signal_reference,rate,bar_index,bar_time,bar_time_text,is_bar_time_next_available,bar_time_next,wave_bars_from_start,is_peak,is_added_point,pips_diff,is_fibonacci_available,fibonacci_percent,is_fibonacci_expansion_available,fibonacci_expansion_percent,is_elliot_alphabet,elliot_index,elliot_label,is_sub_elliot_available,sub_elliot_index,sub_elliot_label,is_original_elliot_available,org_elliot_index,org_elliot_label,is_correct";
    }

    /**
     * Pointの列型と値を確認して読み取る。
     */
    bool readPoint(const int fromRequest, ZigZagElliotAlertPointEntity &fromEntity) {
        ZeroMemory(fromEntity);

        return this.readLongValue(fromRequest, 0, fromEntity.id)
            && this.readLongValue(fromRequest, 1, fromEntity.alertTimeFrameId)
            && this.readIntValue(fromRequest, 2, fromEntity.pointOrder)
            && this.readIntValue(fromRequest, 3, fromEntity.isLatest, true)
            && this.readIntValue(fromRequest, 4, fromEntity.isSignalReference, true)
            && this.readDoubleValue(fromRequest, 5, fromEntity.rate)
            && this.readIntValue(fromRequest, 6, fromEntity.barIndex)
            && this.readTimeValue(fromRequest, 7, fromEntity.barTime)
            && this.readTextValue(fromRequest, 8, fromEntity.barTimeText)
            && this.readIntValue(fromRequest, 9, fromEntity.isBarTimeNextAvailable, true)
            && this.readTimeValue(fromRequest, 10, fromEntity.barTimeNext)
            && this.readIntValue(fromRequest, 11, fromEntity.waveBarsFromStart)
            && this.readIntValue(fromRequest, 12, fromEntity.isPeak, true)
            && this.readIntValue(fromRequest, 13, fromEntity.isAddedPoint, true)
            && this.readDoubleValue(fromRequest, 14, fromEntity.pipsDiff)
            && this.readIntValue(fromRequest, 15, fromEntity.isFibonacciAvailable, true)
            && this.readDoubleValue(fromRequest, 16, fromEntity.fibonacciPercent)
            && this.readIntValue(fromRequest, 17, fromEntity.isFibonacciExpansionAvailable, true)
            && this.readDoubleValue(fromRequest, 18, fromEntity.fibonacciExpansionPercent)
            && this.readIntValue(fromRequest, 19, fromEntity.isElliotAlphabet, true)
            && this.readIntValue(fromRequest, 20, fromEntity.elliotIndex)
            && this.readTextValue(fromRequest, 21, fromEntity.elliotLabel)
            && this.readIntValue(fromRequest, 22, fromEntity.isSubElliotAvailable, true)
            && this.readIntValue(fromRequest, 23, fromEntity.subElliotIndex)
            && this.readTextValue(fromRequest, 24, fromEntity.subElliotLabel)
            && this.readIntValue(fromRequest, 25, fromEntity.isOriginalElliotAvailable, true)
            && this.readIntValue(fromRequest, 26, fromEntity.orgElliotIndex)
            && this.readTextValue(fromRequest, 27, fromEntity.orgElliotLabel)
            && this.readIntValue(fromRequest, 28, fromEntity.isCorrect, true);
    }

};

#endif
