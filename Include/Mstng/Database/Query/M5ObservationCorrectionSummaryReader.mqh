//+------------------------------------------------------------------+
//|                         M5ObservationCorrectionSummaryReader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_CORRECTION_SUMMARY_READER_MQH
#define MSTNG_M5_OBSERVATION_CORRECTION_SUMMARY_READER_MQH

#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Common\ElliotCorrectionState.mqh>
#include <Mstng\Common\M5BarInterval.mqh>
#include <Mstng\Database\Query\M5ObservationCorrectionSqlBuilder.mqh>
#include <Mstng\Database\Query\M5ObservationIdentity.mqh>
#include <Mstng\Database\Query\M5ObservationRecordSearch.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Database\SqliteDatabase.mqh>

/**
 * 保存観測の補正照合結果。読込失敗時は消去した補正表示を反映する。
 */
enum ENUM_M5_CORRECTION_SUMMARY_RESULT {
    M5_CORRECTION_SUMMARY_FAILED,
    M5_CORRECTION_SUMMARY_UNCHANGED,
    M5_CORRECTION_SUMMARY_RELOADED
};

/**
 * 観測の読込区間に対応する補正状態だけを読み、一致した観測へ反映する。
 * 前後パネルの復元は選択時に限定し、未作成・読込失敗時も通常観測を表示する。
 */
class M5ObservationCorrectionSummaryReader {
public:
    /**
     * 表示ごとに独立した読取接続を管理する。
     */
    M5ObservationCorrectionSummaryReader() {
        this.handle = INVALID_HANDLE;
        this.dataVersion = 0;
        this.missingFileCleared = false;
        this.openingSql = "";
    }

    /**
     * 表示終了時に補正DBの接続を解放する。
     */
    ~M5ObservationCorrectionSummaryReader() {
        this.close();
    }

    /**
     * 接続をまたいで更新番号を比較しないよう、照合済みの状態も破棄する。
     */
    void close() {
        if (this.handle != INVALID_HANDLE) {
            DatabaseClose(this.handle);
            this.handle = INVALID_HANDLE;
        }

        this.dataVersion = 0;
        this.missingFileCleared = false;
        this.openingSql = "";
    }

    /**
     * 新規取得分は必ず照合し、既存の表示配列だけは同じ対象範囲・更新番号なら結果を保持する。
     * 補正DBの不在が続く間も毎回存在を確認し、同じ配列の再消去だけを省く。
     * 差分読込の開始時刻は全範囲と異なるため、次の全範囲照合を省略しない。
     * @param fromRetained 観測の差し替えや差分統合がなく、代表記録も変わらない場合true。
     * @param fromSeconds 表示足の秒数。上位足では結合後の開始時刻だけを照合する。
     */
    ENUM_M5_CORRECTION_SUMMARY_RESULT apply(M5ObservationSummary &fromRecords[], const string fromFile,
            const string fromObservationFile, const bool fromCommon, const string fromMode,
            const string fromSymbol, const datetime fromStart, const datetime fromEnd, const bool fromRetained,
            const int fromSeconds = M5_BAR_SECONDS) {
        int count = ArraySize(fromRecords);
        bool sameTarget = fromRetained && (this.missingFileCleared || this.dataVersion > 0)
            && fromFile == this.fileName && fromCommon == this.common
            && fromStart == this.startTime && fromEnd == this.endTime
            && fromObservationFile == this.observationFile && fromMode == this.mode
            && fromSymbol == this.symbol && fromSeconds == this.displaySeconds;
        int folder = 0;
        if (fromCommon) {
            folder = FILE_COMMON;
        }

        bool missing = count > 0 && (fromFile == "" || !FileIsExist(fromFile, folder));
        if (missing && this.missingFileCleared && sameTarget) {
            return M5_CORRECTION_SUMMARY_UNCHANGED;
        }

        if (count == 0 || missing || !this.ensureConnected(fromFile, fromCommon)) {
            this.close();
            clearStates(fromRecords);
            if (missing) {
                this.missingFileCleared = true;
                this.fileName = fromFile;
                this.common = fromCommon;
                this.rememberTarget(fromObservationFile, fromMode, fromSymbol, fromStart, fromEnd, fromSeconds);
            }

            return M5_CORRECTION_SUMMARY_FAILED;
        }

        // 照合中に別接続がコミットした変更は次の照合で検出する。
        long version = SqliteDatabase::readDataVersion(this.handle);
        if (sameTarget && version > 0 && version == this.dataVersion) {
            return M5_CORRECTION_SUMMARY_UNCHANGED;
        }

        clearStates(fromRecords);

        // 保持中の上位足は代表時刻を含むSQLだけを再利用し、補正DBは毎回照合する。
        string sql = "";
        if (fromSeconds > M5_BAR_SECONDS && sameTarget && version > 0) {
            sql = this.openingSql;
        }
        if (sql == "") {
            sql = M5ObservationCorrectionSqlBuilder::build(fromRecords, fromSeconds);
        }

        int request = DatabasePrepare(this.handle, sql);
        if (request == INVALID_HANDLE) {
            this.close();

            return M5_CORRECTION_SUMMARY_FAILED;
        }

        bool success = M5ObservationCorrectionSqlBuilder::bind(request, fromRecords, fromMode,
            fromSymbol, fromObservationFile, fromCommon)
            && readStates(request, fromRecords);
        DatabaseFinalize(request);
        if (!success) {
            clearStates(fromRecords);
            this.close();

            return M5_CORRECTION_SUMMARY_FAILED;
        }

        this.dataVersion = version;
        this.rememberTarget(fromObservationFile, fromMode, fromSymbol, fromStart, fromEnd, fromSeconds);
        if (fromSeconds > M5_BAR_SECONDS && version > 0) {
            this.openingSql = sql;
        } else {
            this.openingSql = "";
        }

        return M5_CORRECTION_SUMMARY_RELOADED;
    }

private:
    /** 読み取り専用の補正DB接続。 */
    int handle;

    /** 接続中または不在を確認した補正DBファイル名。 */
    string fileName;

    /** 補正DBが見つからず、対象の補正状態を消去済みの場合true。 */
    bool missingFileCleared;

    /** 共通フォルダーを参照する場合true。 */
    bool common;

    /** 最後の照合開始時に取得した更新番号。0は再利用不可。 */
    long dataVersion;

    /** 前回の照合対象の開始時刻。 */
    datetime startTime;

    /** 前回の照合対象の終了時刻。 */
    datetime endTime;

    /** 照合元の通常観測DB。 */
    string observationFile;

    /** 照合したLIVEまたはTESTERの区分。 */
    string mode;

    /** 照合した銘柄。 */
    string symbol;

    /** 直近の照合で使用した表示足の秒数。 */
    int displaySeconds;

    /** 最後に照合が成功した上位足の開始時刻を含むSQL。 */
    string openingSql;

    /**
     * 照合成功時とファイル不在による消去時に、結果を保持できる対象を記録する。
     */
    void rememberTarget(const string fromObservationFile, const string fromMode, const string fromSymbol,
            const datetime fromStart, const datetime fromEnd, const int fromSeconds) {
        this.startTime = fromStart;
        this.endTime = fromEnd;
        this.observationFile = fromObservationFile;
        this.mode = fromMode;
        this.symbol = fromSymbol;
        this.displaySeconds = fromSeconds;
    }

    /**
     * 存在確認済みの同じ補正DBの接続だけを再利用する。
     */
    bool ensureConnected(const string fromFile, const bool fromCommon) {
        if (this.handle != INVALID_HANDLE && this.fileName == fromFile && this.common == fromCommon) {
            return true;
        }

        uint flags = DATABASE_OPEN_READONLY;
        if (fromCommon) {
            flags |= DATABASE_OPEN_COMMON;
        }

        this.close();
        this.handle = DatabaseOpen(fromFile, flags);
        this.fileName = fromFile;
        this.common = fromCommon;

        return this.handle != INVALID_HANDLE;
    }

    /**
     * 通常観測や通貨強弱には触れず、補正状態の情報だけを初期化する。
     */
    static void clearStates(M5ObservationSummary &fromRecords[]) {
        int count = ArraySize(fromRecords);
        for (int i = 0; i < count; i++) {
            fromRecords[i].correctionState = "";
            fromRecords[i].correctionTimeFrame = PERIOD_CURRENT;
        }
    }

    /**
     * 一致する記録が複数ある場合は、詳細読込と同じく最大の補正IDを採用する。
     */
    static bool readStates(const int fromRequest, M5ObservationSummary &fromRecords[]) {
        bool measure = DrawWorkload::isActive();
        ulong started = 0;
        ulong applied = 0;
        if (measure) {
            started = GetMicrosecondCount();
        }

        while (true) {
            ResetLastError();
            if (!DatabaseRead(fromRequest)) {
                bool completed = GetLastError() == ERR_DATABASE_NO_MORE_DATA;
                if (measure) {
                    DrawWorkload::recordOperation(workloadCorrectionSql, GetMicrosecondCount() - started - applied);
                    DrawWorkload::recordOperation(workloadCorrectionApply, applied);
                }

                return completed;
            }

            long barTime = 0;
            long runId = 0;
            long observationId = 0;
            string runUid = "";
            string hash = "";
            string state = "";
            int timeFrame = PERIOD_CURRENT;
            if (!DatabaseColumnLong(fromRequest, 0, barTime) || !DatabaseColumnLong(fromRequest, 1, runId)
                    || !DatabaseColumnText(fromRequest, 2, runUid) || !DatabaseColumnLong(fromRequest, 3, observationId)
                    || !DatabaseColumnText(fromRequest, 4, hash) || !DatabaseColumnText(fromRequest, 5, state)
                    || !DatabaseColumnInteger(fromRequest, 6, timeFrame)) {
                return false;
            }

            ulong applyStart = 0;
            if (measure) {
                applyStart = GetMicrosecondCount();
            }

            int index = findObservation(fromRecords, (datetime)barTime, runId, runUid, observationId, hash);
            if (index >= 0) {
                fromRecords[index].correctionState = state;
                fromRecords[index].correctionTimeFrame = PERIOD_CURRENT;
                if (state == ElliotCorrectionState::APPLIED) {
                    fromRecords[index].correctionTimeFrame = timeFrame;
                }
            }

            if (measure) {
                applied += GetMicrosecondCount() - applyStart;
            }
        }
    }

    /**
     * 同じ時刻でも実行・観測・保存内容のいずれかが異なる場合は関連付けない。
     */
    static int findObservation(const M5ObservationSummary &fromRecords[], const datetime fromTime,
            const long fromRunId, const string fromUid, const long fromId, const string fromHash) {
        int first = M5ObservationRecordSearch::findRecordIndex(fromRecords, fromTime);
        if (first < 0 || !M5ObservationIdentity::hasCorrectionKey(fromRecords[first])
                || !M5ObservationIdentity::matches(fromRecords[first], fromRunId, fromUid, fromId, fromHash)) {
            return -1;
        }

        return first;
    }
};

#endif // MSTNG_M5_OBSERVATION_CORRECTION_SUMMARY_READER_MQH
