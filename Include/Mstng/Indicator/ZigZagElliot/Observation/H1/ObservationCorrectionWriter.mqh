//+------------------------------------------------------------------+
//|                                  ObservationCorrectionWriter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_CORRECTION_WRITER_MQH
#define MSTNG_ZZE_OBSERVATION_CORRECTION_WRITER_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\M5ObservationCorrectionCapture.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationAllStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationQueueItem.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationDatabaseSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationRunSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationCycleTiming.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 元観測の保存後に補正の所有権を引き継ぎ、元観測の照合と補正DBの保存を独立して再試行する。
 */
class ObservationCorrectionWriter {
public:
    /**
     * Run終了時に補正の所有権と再試行状態を解放する。
     */
    void clear() {
        this.correctionQueue.Clear();
        this.nextCorrectionRetryTime = 0;
        this.correctionDroppedCount = 0;
    }

    /**
     * @return 補正待ち件数。
     */
    int pendingCount() { return this.correctionQueue.Total(); }

    /**
     * @return 保存待ちに追加できなかった補正件数。
     */
    int droppedCount() const { return this.correctionDroppedCount; }

    /**
     * 保存済みの元観測と固定補正を専用FIFOへ引き継ぐ。失敗しても通常観測は保存済み。
     * @return 所有権を引き継いだ場合true。falseの場合は呼出元が解放する。
     */
    bool retainCorrectionSnapshot(
        H1ElliotObservationQueueItem *fromItem,
        ObservationDatabaseSession &fromDatabase,
        const ObservationRunSettings &fromSettings,
        Logger &fromLogger,
        H1ElliotObservationAllStatus &fromStatus
    ) {
        if (fromItem.correction == NULL) {
            return false;
        }

        if (fromItem.snapshot.observation.runId != fromDatabase.databaseRun.id) {
            fromStatus.correction.skipped++;
            return false;
        }

        if (this.correctionQueue.Total() < fromSettings.queueCapacity && this.correctionQueue.Add(fromItem)) {
            return true;
        }

        this.correctionDroppedCount++;
        fromLogger.error(__FUNCTION__, StringFormat(
            "Correction queue unavailable; new correction discarded, original saved. symbol=%s bar=%s observationId=%I64d queued=%d dropped=%d",
            fromItem.symbolName, this.formatDateTime(fromItem.anchorBarTime), fromItem.snapshot.observation.id,
            this.correctionQueue.Total(), this.correctionDroppedCount
        ));

        return false;
    }

    /**
     * 通常観測の保存後に補正だけを再試行する。照合失敗も通常FIFOへ戻さない。
     * 復旧時は1巡回28件までとし、残りは次回へ持ち越す。
     */
    void drainCorrectionQueue(
        ObservationDatabaseSession &fromDatabase,
        M5ObservationCycleTiming &fromTiming,
        const ObservationRunSettings &fromSettings,
        Logger &fromLogger,
        H1ElliotObservationAllStatus &fromStatus,
        M5ObservationCorrectionCapture &fromCapture
    ) {
        if (this.correctionQueue.Total() == 0 || !fromDatabase.databaseReady
                || fromDatabase.observationPersistenceService == NULL) {
            return;
        }

        datetime localTime = TimeLocal();
        if (this.nextCorrectionRetryTime > localTime) {
            return;
        }

        int processed = 0;
        while (this.correctionQueue.Total() > 0 && processed < 28) {
            H1ElliotObservationQueueItem *queueItem = this.correctionQueue.At(0);
            processed++;
            if (queueItem == NULL) {
                this.correctionQueue.Delete(0);
                continue;
            }

            if (queueItem.snapshot.observation.runId != fromDatabase.databaseRun.id) {
                fromStatus.correction.skipped++;
                fromLogger.error(__FUNCTION__, "Correction run changed; frozen correction is not attached");
                this.correctionQueue.Delete(0);
                continue;
            }

            if (!queueItem.correctionSourceVerified) {
                ulong verifyStart = GetMicrosecondCount();
                int snapshotMatch = fromDatabase.observationPersistenceService.compareStoredSnapshot(queueItem.snapshot.observation);
                fromTiming.verifyUs += GetMicrosecondCount() - verifyStart;
                if (snapshotMatch < 0) {
                    fromStatus.correction.verificationFailures++;
                    fromStatus.correction.waitReason = "元観測照合待ち";
                    fromLogger.error(__FUNCTION__, "Correction source verification failed; original observations continue");
                    this.nextCorrectionRetryTime = localTime + fromSettings.databaseRetrySeconds;
                    return;
                }

                if (snapshotMatch == 0) {
                    fromStatus.correction.skipped++;
                    fromLogger.info(__FUNCTION__, "Stored observation differs from captured analysis; correction is not attached");
                    this.correctionQueue.Delete(0);
                    continue;
                }

                queueItem.correctionSourceVerified = true;
            }

            ulong correctionSaveStart = GetMicrosecondCount();
            bool correctionSaved = fromCapture.save(queueItem.correction, fromDatabase.databaseRun, queueItem.snapshot,
                fromSettings.databaseFileName, fromSettings.databaseUseCommonFolder);
            fromTiming.correctionSaveUs += GetMicrosecondCount() - correctionSaveStart;
            fromTiming.correctionSaves++;
            if (!correctionSaved) {
                fromStatus.correction.saveFailures++;
                fromStatus.correction.waitReason = "補正DB再試行待ち";
                this.nextCorrectionRetryTime = localTime + fromSettings.databaseRetrySeconds;
                return;
            }

            fromStatus.correction.saved++;
            fromStatus.correction.waitReason = "";
            this.nextCorrectionRetryTime = 0;
            this.correctionQueue.Delete(0);
        }
    }

private:
    /** 通常観測の保存後に所有権を引き継ぐ補正専用FIFO。 */
    CArrayObj correctionQueue;

    /** 補正FIFO満杯・追加失敗で破棄した新規補正記録数。 */
    int correctionDroppedCount;

    /** 通常DBと独立した補正保存・元観測照合の再試行時刻。 */
    datetime nextCorrectionRetryTime;

    /**
     * datetimeをログ表示用文字列へ変換する。
     *
     * @param fromDateTime 変換対象日時
     * @return 日時文字列
     */
    string formatDateTime(const datetime fromDateTime) {
        if (fromDateTime <= 0) {
            return "";
        }

        return TimeToString(fromDateTime, TIME_DATE | TIME_SECONDS);
    }
};

#endif // MSTNG_ZZE_OBSERVATION_CORRECTION_WRITER_MQH
