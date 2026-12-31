//+------------------------------------------------------------------+
//|                                   Mtf3In3AlertSnapshotWriter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_MTF3_IN3_ALERT_SNAPSHOT_WRITER_MQH
#define MSTNG_INDICATOR_MTF3_IN3_ALERT_SNAPSHOT_WRITER_MQH

#include <Mstng\Common\AlertSaveTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Database\Entity\Alert\ZigZagElliotAlertRunEntity.mqh>
#include <Mstng\Database\ZigZagElliotAlertDatabaseContext.mqh>
#include <Mstng\ExpertAdvisor\Snapshot\Mtf3In3AlertSnapshotBuilder.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Save\Mtf3In3AlertSavePeriod.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotJudgmentResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Tester\ZigZagElliotTesterProgress.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\JpyPipConversionCapture.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 通常版アラートの保存期間判定とスナップショット保存・結果通知を担当する。
 * DB接続・Run・分析・進捗の所有権は取得せず、呼び出し時に借用する。
 */
class Mtf3In3AlertSnapshotWriter {
public:
    /**
     * 保留中のスナップショットがない状態で開始する。
     */
    Mtf3In3AlertSnapshotWriter() {
        this.pendingCount = 0;
        this.overflowCount = 0;
        this.nextRetryTick = 0;
    }

    /**
     * 接続解放前に終了しても保留分を解放する。
     */
    ~Mtf3In3AlertSnapshotWriter() {
        this.reset();
    }

    /**
     * 設定された保存開始サーバー日時とログの市場情報を設定する。
     */
    void initialize(MarketContext &fromMarketContext, const datetime fromSaveStartTime) {
        this.reset();
        this.savePeriod.initialize(fromSaveStartTime);
        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(fromMarketContext);
    }

    /**
     * DB解放時は未保存件数を記録し、前のRunの保留分を次の接続へ持ち越さない。
     * 到達と初回保存の記録状態を消去し、設定日時は維持する。
     */
    void reset() {
        if (this.pendingCount > 0) {
            this.logger.error(__FUNCTION__, StringFormat(
                "MTF_3in3 pending alert snapshots discarded. runId=%I64d pending=%d firstEventUid=%s overflowCount=%d",
                this.pendingSnapshots[0].alert.runId, this.pendingCount,
                this.pendingSnapshots[0].alert.eventUid, this.overflowCount));
        }

        for (int i = 0; i < this.pendingCount; i++) {
            delete this.pendingSnapshots[i];
            this.pendingSnapshots[i] = NULL;
        }

        this.pendingCount = 0;
        this.overflowCount = 0;
        this.nextRetryTick = 0;
        this.savePeriod.reset();
    }

    /**
     * 分析後の現在足が保存対象か判定し、対象期間への初回到達を記録する。
     * アラート非成立時にも呼び、売買判定・CSV出力は制限しない。
     */
    bool isSaveAllowed(ElliotAll *fromElliotAll, const bool fromEnabled, const bool fromReady) {
        bool isDatabaseSaveAllowed = false;
        if (fromEnabled
                && fromReady
                && fromElliotAll != NULL
                && fromElliotAll.isAnalysisSucceeded
                && fromElliotAll.elliotCurrent != NULL) {
            datetime currentBarTime =
                fromElliotAll.elliotCurrent.currentOhlcBarTime;
            isDatabaseSaveAllowed =
                this.savePeriod.isDatabaseSaveTimeReached(currentBarTime);

            if (isDatabaseSaveAllowed && this.savePeriod.markPeriodReached()) {
                this.logger.info(
                    __FUNCTION__,
                    StringFormat(
                        "ZigZagElliot database save period reached. start=%s currentBar=%s",
                        this.formatDatabaseSaveStartTime(
                            this.getEffectiveDatabaseSaveStartTime()
                        ),
                        TimeToString(currentBarTime, TIME_DATE | TIME_SECONDS)
                    )
                );
            }
        }

        return isDatabaseSaveAllowed;
    }

    /**
     * 保存対象と判定済みのアラートを固定し、元分析と補正分析を一括保存する。
     * 保存成功後だけ進捗へ通知する。保存失敗は呼出元のCSV出力を妨げない。
     * 各ポインタは呼出元が初期化済みのものを渡す。進捗はNULLでもよい。
     */
    void save(ElliotAll *fromElliotAll, ZigZagElliotJudgmentResult &fromJudgment,
            const H1RangeWarning &fromWarning,
            const ZigZagElliotAlertRunEntity &fromRun, ZigZagElliotAlertDatabaseContext *fromContext,
            ZigZagElliotTesterProgress *fromProgress) {
        Mtf3In3AlertSnapshot *snapshot = new Mtf3In3AlertSnapshot();
        if (snapshot == NULL) {
            this.logger.error(__FUNCTION__, "MTF_3in3 alert database snapshot allocation failed");
            return;
        }

        if (!this.buildSnapshot(fromElliotAll, fromJudgment, fromWarning, fromRun, snapshot)) {
            delete snapshot;
            this.logger.error(__FUNCTION__, "MTF_3in3 alert database snapshot build failed");
            return;
        }

        if (this.isPending(snapshot)) {
            delete snapshot;
            return;
        }

        if (!this.persistSnapshot(fromContext, snapshot)) {
            this.retainFailedSnapshot(snapshot);
            return;
        }

        this.recordProgress(fromProgress, snapshot, __FUNCTION__);
        this.recordFirstSave(fromRun.id, snapshot.alert.currentBarTime, __FUNCTION__);
        delete snapshot;
    }

    /**
     * 通常タイマー1回で最大1件を再保存する。失敗時は末尾へ回し、後続を止め続けない。
     * 保留がなければ時刻取得もDBアクセスも行わない。
     */
    void retryPendingSnapshotIfDue(const ZigZagElliotAlertRunEntity &fromRun,
            ZigZagElliotAlertDatabaseContext *fromContext, ZigZagElliotTesterProgress *fromProgress) {
        if (this.pendingCount == 0 || GetTickCount64() < this.nextRetryTick || fromContext == NULL) {
            return;
        }

        if (!this.isPendingRun(fromRun)) {
            this.reset();

            return;
        }

        this.retryFirstSnapshot(fromContext, fromProgress, __FUNCTION__);
    }

    /**
     * 接続を閉じる直前だけ、通常タイマーの待機期限を待たずに保留分を各1回まで再保存する。
     * 100ms経過または2件連続失敗で次の保存を止める。実行中の保存は中断しない。
     */
    void retryPendingSnapshotsBeforeClose(const ZigZagElliotAlertRunEntity &fromRun,
            ZigZagElliotAlertDatabaseContext *fromContext) {
        if (this.pendingCount == 0 || fromContext == NULL || !this.isPendingRun(fromRun)) {
            return;
        }

        ulong started = GetMicrosecondCount();
        if (!fromContext.disableBusyWaitForFinalSaveBeforeClose()) {
            this.logger.error(__FUNCTION__, StringFormat(
                "MTF_3in3 alert database final retry skipped. busy timeout unavailable. runId=%I64d pending=%d",
                fromRun.id, this.pendingCount));

            return;
        }

        int initialCount = this.pendingCount;
        int attempts = 0;
        int consecutiveFailures = 0;
        while (attempts < initialCount && consecutiveFailures < 2
                && GetMicrosecondCount() - started < 100000 && this.isPendingRun(fromRun)) {
            attempts++;
            if (this.retryFirstSnapshot(fromContext, NULL, __FUNCTION__)) {
                consecutiveFailures = 0;
            } else {
                consecutiveFailures++;
            }
        }

        this.logger.info(__FUNCTION__, StringFormat(
            "MTF_3in3 alert database final retry. runId=%I64d attempts=%d saved=%d pending=%d elapsedUs=%I64u",
            fromRun.id, attempts, initialCount - this.pendingCount, this.pendingCount, GetMicrosecondCount() - started));
    }

    /**
     * 実行モードへ適用するDB保存開始日時を取得する。
     *
     * @return テスターの設定日時。LIVEは0
     */
    datetime getEffectiveDatabaseSaveStartTime() {
        return this.savePeriod.getEffectiveDatabaseSaveStartTime();
    }

    /**
     * DB保存開始日時を設定記録とログ用の文字列へ変換する。
     *
     * @param fromSaveStartTime 保存開始サーバー時刻
     * @return 日時制限なしは0、それ以外は秒までの日時文字列
     */
    static string formatDatabaseSaveStartTime(const datetime fromSaveStartTime) {
        if (fromSaveStartTime == 0) {
            return "0";
        }

        return TimeToString(fromSaveStartTime, TIME_DATE | TIME_SECONDS);
    }

    /**
     * 年切替後も元の接続で再試行する必要があるか返す。
     */
    bool hasPending() const { return this.pendingCount > 0; }

private:
    /** 通常チャートで保存に失敗した生成済みスナップショットだけを所有する。 */
    Mtf3In3AlertSnapshot *pendingSnapshots[16];

    /** 先頭から連続して使用している保留件数。 */
    int pendingCount;

    /** 現在のRunで保留上限を超えて破棄した件数。 */
    int overflowCount;

    /** DB失敗後に次の再試行を許可する時刻（ミリ秒）。 */
    ulong nextRetryTick;

    /** 保存開始日時と接続ごとの初回記録。 */
    Mtf3In3AlertSavePeriod savePeriod;

    /** 保存処理のロガー。 */
    Logger logger;

    /**
     * 先頭の保留分が登録済みのRunと一致するか、IDとイベント識別子の両方で確認する。
     */
    bool isPendingRun(const ZigZagElliotAlertRunEntity &fromRun) {
        if (this.pendingCount == 0 || fromRun.id <= 0 || fromRun.runUid == "") {
            return false;
        }

        Mtf3In3AlertSnapshot *snapshot = this.pendingSnapshots[0];

        return snapshot.alert.runId == fromRun.id
            && snapshot.alert.eventUid == fromRun.runUid + "|" + snapshot.alert.marketSignalKey;
    }

    /**
     * Run照合済みの先頭1件を再保存する。成功した分だけ解放し、失敗した分は末尾へ回す。
     * @return 保存に成功した場合true
     */
    bool retryFirstSnapshot(ZigZagElliotAlertDatabaseContext *fromContext,
            ZigZagElliotTesterProgress *fromProgress, const string fromMethod) {
        Mtf3In3AlertSnapshot *snapshot = this.pendingSnapshots[0];
        ulong started = GetMicrosecondCount();
        bool saved = this.persistSnapshot(fromContext, snapshot);
        DrawWorkload::recordAlertRetry(started, saved);

        for (int i = 1; i < this.pendingCount; i++) {
            this.pendingSnapshots[i - 1] = this.pendingSnapshots[i];
        }

        if (!saved) {
            this.pendingSnapshots[this.pendingCount - 1] = snapshot;
            this.nextRetryTick = GetTickCount64() + 30000;
            this.logger.error(fromMethod, StringFormat(
                "MTF_3in3 alert database retry failed. eventUid=%s pending=%d",
                snapshot.alert.eventUid, this.pendingCount));

            return false;
        }

        this.pendingCount--;
        this.pendingSnapshots[this.pendingCount] = NULL;
        this.nextRetryTick = 0;
        this.recordProgress(fromProgress, snapshot, fromMethod);
        this.logger.info(fromMethod, StringFormat(
            "MTF_3in3 alert database retry succeeded. eventUid=%s alertId=%I64d pending=%d",
            snapshot.alert.eventUid, snapshot.alert.id, this.pendingCount));
        delete snapshot;

        return true;
    }

    /**
     * 同じRunの同じイベントは、最初に固定した未保存分を優先する。
     */
    bool isPending(const Mtf3In3AlertSnapshot &fromSnapshot) {
        for (int i = 0; i < this.pendingCount; i++) {
            if (this.pendingSnapshots[i].alert.runId == fromSnapshot.alert.runId
                    && this.pendingSnapshots[i].alert.eventUid == fromSnapshot.alert.eventUid) {
                return true;
            }
        }

        return false;
    }

    /**
     * 保存失敗後の所有権を引き取る。タイマーのないテスターと満杯時は今回分だけを解放する。
     */
    void retainFailedSnapshot(Mtf3In3AlertSnapshot *fromSnapshot) {
        if (Util::isStrategyTester()) {
            this.logger.error(__FUNCTION__, "MTF_3in3 alert database save failed");
            delete fromSnapshot;
            return;
        }

        if (this.pendingCount >= ArraySize(this.pendingSnapshots)) {
            // 保存失敗直後に通常タイマーで再度ロック待ちしない。
            this.nextRetryTick = GetTickCount64() + 30000;
            this.overflowCount++;
            this.logger.error(__FUNCTION__, StringFormat(
                "MTF_3in3 alert database save failed. retry queue full, discarded eventUid=%s pending=%d runId=%I64d overflowCount=%d",
                fromSnapshot.alert.eventUid, this.pendingCount, fromSnapshot.alert.runId, this.overflowCount));
            delete fromSnapshot;

            return;
        }

        if (this.pendingCount == 0) {
            this.nextRetryTick = GetTickCount64() + 30000;
        }

        this.pendingSnapshots[this.pendingCount] = fromSnapshot;
        this.pendingCount++;
        this.logger.error(__FUNCTION__, StringFormat(
            "MTF_3in3 alert database save failed. retry scheduled eventUid=%s pending=%d",
            fromSnapshot.alert.eventUid, this.pendingCount));
    }

    /**
     * 元分析と採用した補正分析を固定し、保存先Runと判定時点のH1値幅注意を付加する。
     */
    bool buildSnapshot(ElliotAll *fromElliotAll, ZigZagElliotJudgmentResult &fromJudgment,
            const H1RangeWarning &fromWarning,
            const ZigZagElliotAlertRunEntity &fromRun, Mtf3In3AlertSnapshot &fromSnapshot) {
        {
            AlertSaveTiming timing(alertSaveBuild);
            if (!Mtf3In3AlertSnapshotBuilder::build(fromElliotAll, fromJudgment.result, fromRun.runUid,
                    "ZIGZAG_ELLIOT", 0, fromJudgment.alertText, fromSnapshot,
                    fromJudgment.selected, fromJudgment.correctionTimeFrame,
                    fromJudgment.judgmentAlertText)) {
                return false;
            }
        }

        fromSnapshot.alert.runId = fromRun.id;
        fromSnapshot.alert.h1RangeWarning = fromWarning;
        if (!fromWarning.enabled && !Util::isStrategyTester()) {
            // 値幅注意OFFでも再試行時の気配に置き換えず、初回の取得失敗もそのまま保持する。
            AlertSaveTiming timing(alertSaveJpy);
            JpyPipConversionCapture::capture(fromSnapshot.alert.symbolName, fromSnapshot.alert.h1RangeWarning.conversion);
        }

        return true;
    }

    /**
     * 元分析と補正分析を一括保存し、採番されたIDを同じスナップショットに受け取る。
     */
    bool persistSnapshot(ZigZagElliotAlertDatabaseContext *fromContext, Mtf3In3AlertSnapshot &fromSnapshot) {
        // 既存行の重複確認後にコミットできなかった場合も、前回の採番を引き継がない。
        fromSnapshot.alert.id = 0;
        ZigZagElliotAlertPersistenceService *persistenceService = fromContext.getPersistenceService();

        return persistenceService != NULL
            && persistenceService.saveSnapshot(fromSnapshot.alert, fromSnapshot.timeFrames,
                fromSnapshot.points, fromSnapshot.correction, fromSnapshot.correctedTimeFrames,
                fromSnapshot.correctedPoints);
    }

    /**
     * DB保存成功後に進捗を更新する。集計失敗時も保存結果は維持する。
     */
    void recordProgress(ZigZagElliotTesterProgress *fromProgress, const Mtf3In3AlertSnapshot &fromSnapshot,
            const string fromMethod) {
        if (fromProgress != NULL
                && !fromProgress.recordSavedAlert(fromSnapshot.alert.id, fromSnapshot.alert.isEntry == 1)) {
            this.logger.error(fromMethod, "tester progress saved alert counter allocation failed");
        }
    }

    /**
     * テスターの保存開始日時以降の初回保存を一度だけ記録する。
     */
    void recordFirstSave(const long fromRunId, const datetime fromCurrentBarTime, const string fromMethod) {
        if (!this.savePeriod.markFirstSave()) {
            return;
        }

        this.logger.info(fromMethod, StringFormat(
            "ZigZagElliot database first alert saved after tester save start. runId=%I64d currentBar=%s",
            fromRunId, TimeToString(fromCurrentBarTime, TIME_DATE | TIME_SECONDS)));
    }
};

#endif
