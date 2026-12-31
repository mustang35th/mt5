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
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationLogFormat.mqh>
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
     * 終了時の最終保存だけ再試行待ちを解除する。
     */
    void allowShutdownRetry() {
        this.nextCorrectionRetryTime = 0;
    }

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
            fromItem.symbolName, ObservationLogFormat::formatDateTime(fromItem.anchorBarTime), fromItem.snapshot.observation.id,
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

            int snapshotMatch = this.verifyCorrectionSource(queueItem, fromDatabase, fromTiming);
            if (snapshotMatch < 0) {
                fromStatus.correction.verificationFailures++;
                this.scheduleCorrectionRetry(localTime, fromSettings, fromStatus, "元観測照合待ち");
                fromLogger.error(__FUNCTION__, "Correction source verification failed; original observations continue");

                return;
            }

            if (snapshotMatch == 0) {
                fromStatus.correction.skipped++;
                fromLogger.info(__FUNCTION__, "Stored observation differs from captured analysis; correction is not attached");
                this.correctionQueue.Delete(0);
                continue;
            }

            if (!this.saveCorrection(queueItem, fromDatabase, fromTiming, fromSettings, fromCapture)) {
                fromStatus.correction.saveFailures++;
                this.scheduleCorrectionRetry(localTime, fromSettings, fromStatus, "補正DB再試行待ち");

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
     * 同一Runの元観測を照合し、一致した場合のみ補正保存の再試行時に結果を再利用する。
     *
     * @return 一致1、不一致0、読込失敗-1。
     */
    int verifyCorrectionSource(H1ElliotObservationQueueItem *fromItem,
            ObservationDatabaseSession &fromDatabase, M5ObservationCycleTiming &fromTiming) {
        if (fromItem.correctionSourceVerified) {
            return 1;
        }

        ulong verifyStart = GetMicrosecondCount();
        int snapshotMatch = fromDatabase.observationPersistenceService.compareStoredSnapshot(
            fromItem.snapshot.observation
        );
        fromTiming.verifyUs += GetMicrosecondCount() - verifyStart;

        if (snapshotMatch > 0) {
            fromItem.correctionSourceVerified = true;
        }

        return snapshotMatch;
    }

    /**
     * 照合済みの固定補正だけを保存し、失敗した試行も計測に含める。
     */
    bool saveCorrection(H1ElliotObservationQueueItem *fromItem, ObservationDatabaseSession &fromDatabase,
            M5ObservationCycleTiming &fromTiming, const ObservationRunSettings &fromSettings,
            M5ObservationCorrectionCapture &fromCapture) {
        ulong correctionSaveStart = GetMicrosecondCount();
        bool correctionSaved = fromCapture.save(
            fromItem.correction, fromDatabase.databaseRun, fromItem.snapshot,
            fromSettings.databaseFileName, fromSettings.databaseUseCommonFolder
        );
        fromTiming.correctionSaveUs += GetMicrosecondCount() - correctionSaveStart;
        fromTiming.correctionSaves++;

        return correctionSaved;
    }

    /**
     * 通常観測のDB接続と再試行時刻を維持し、補正だけを再試行待ちにする。
     */
    void scheduleCorrectionRetry(const datetime fromLocalTime, const ObservationRunSettings &fromSettings,
            H1ElliotObservationAllStatus &fromStatus, const string fromReason) {
        fromStatus.correction.waitReason = fromReason;
        this.nextCorrectionRetryTime = fromLocalTime + fromSettings.databaseRetrySeconds;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_CORRECTION_WRITER_MQH
