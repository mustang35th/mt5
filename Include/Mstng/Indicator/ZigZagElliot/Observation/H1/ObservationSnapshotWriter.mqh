//+------------------------------------------------------------------+
//|                                    ObservationSnapshotWriter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_SNAPSHOT_WRITER_MQH
#define MSTNG_ZZE_OBSERVATION_SNAPSHOT_WRITER_MQH

#include <Arrays\ArrayObj.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationAllStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationQueueItem.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationCorrectionWriter.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationDatabaseSession.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationLogFormat.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationRunSettings.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\Update\M5ObservationCycleTiming.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 通常観測を生成順に保存し、保存成功後に限って固定済みの補正へ所有権を引き渡す。
 */
class ObservationSnapshotWriter {
public:
    /** 最後にDB保存できたサーバー時刻。 */
    datetime lastDatabaseSaveServerTime;

    /** 起動後に保存完了したSnapshot総数。 */
    int totalSavedCount;

    /**
     * 保存済み件数と未保存の観測を初期化する。
     */
    void clear() {
        this.snapshotQueue.Clear();
        this.totalSavedCount = 0;
        this.lastDatabaseSaveServerTime = 0;
    }

    /**
     * @return 通常DBへの保存待ち件数。
     */
    int pendingCount() { return this.snapshotQueue.Total(); }

    /**
     * 生成した観測を受け取る。追加失敗時は呼出元が解放する。
     */
    bool enqueue(H1ElliotObservationQueueItem *fromItem) {
        return this.snapshotQueue.Add(fromItem);
    }

    /**
     * FIFO先頭からSnapshotを保存する。M5は最大28件ずつまとめる。
     *
     * 単件保存にも失敗した場合は順序を維持して停止し、DB接続を再初期化する。
     * @param fromLimit 終了時の処理件数上限。0は全件。
     */
    void drainSnapshotQueue(
        ObservationDatabaseSession &fromDatabase,
        ObservationSymbolState &fromSymbols,
        M5ObservationCycleTiming &fromTiming,
        const ObservationRunSettings &fromSettings,
        Logger &fromLogger,
        H1ElliotObservationAllStatus &fromStatus,
        ObservationCorrectionWriter &fromCorrections,
        const bool fromM5,
        const int fromLimit = 0
    ) {
        if (this.snapshotQueue.Total() == 0
                || !fromDatabase.databaseReady
                || fromDatabase.observationPersistenceService == NULL) {
            return;
        }

        datetime localTime = TimeLocal();

        if (fromDatabase.nextDatabaseRetryTime > localTime) {
            return;
        }

        int remaining = this.snapshotQueue.Total();
        if (fromLimit > 0 && remaining > fromLimit) {
            remaining = fromLimit;
        }

        int batchRemaining = 0;
        while (this.snapshotQueue.Total() > 0 && remaining > 0) {
            if (fromM5 && batchRemaining == 0 && remaining > 1) {
                batchRemaining = remaining;
                if (batchRemaining > 28) {
                    batchRemaining = 28;
                }

                this.trySaveM5Batch(fromDatabase, fromTiming, batchRemaining);
            }

            remaining--;
            if (batchRemaining > 0) {
                batchRemaining--;
            }

            H1ElliotObservationQueueItem *queueItem =
                this.snapshotQueue.At(0);

            if (queueItem == NULL) {
                this.snapshotQueue.Delete(0);
                continue;
            }

            long expectedRunId = fromDatabase.databaseRun.id;
            if (!this.saveObservation(queueItem, expectedRunId, fromDatabase, fromTiming, fromM5)) {
                this.scheduleSnapshotRetry(queueItem, fromSymbols, fromDatabase, localTime, fromSettings);

                return;
            }

            queueItem.observationSaved = true;

            bool isExistingRun =
                queueItem.snapshot.observation.runId != expectedRunId;
            string savedMessage = "DB保存完了";

            if (isExistingRun) {
                savedMessage = "既存の観測を保持（保存済み）";
                fromLogger.info(
                    __FUNCTION__,
                    StringFormat(
                        "Existing observation from another run is retained. symbol=%s anchor=%s currentRunId=%I64d existingRunId=%I64d",
                        queueItem.symbolName,
                        ObservationLogFormat::formatDateTime(queueItem.anchorBarTime),
                        expectedRunId,
                        queueItem.snapshot.observation.runId
                    )
                );
            }

            fromSymbols.markSaved(queueItem.symbolName, queueItem.anchorBarTime, savedMessage);
            this.totalSavedCount++;
            this.lastDatabaseSaveServerTime = TimeCurrent();
            fromDatabase.nextDatabaseRetryTime = 0;

            if (fromCorrections.retainCorrectionSnapshot(
                    queueItem, fromDatabase, fromSettings, fromLogger, fromStatus
                )) {
                this.snapshotQueue.Detach(0);
            } else {
                this.snapshotQueue.Delete(0);
            }
        }
    }

private:
    /** Snapshotの所有権を持つ先入れ先出しキュー。 */
    CArrayObj snapshotQueue;

    /**
     * 先頭の未保存分だけをまとめ、コミット成功後に保存済みへ切り替える。
     * 確保・保存失敗時は従来の単件保存で先頭から障害箇所まで処理する。
     */
    void trySaveM5Batch(ObservationDatabaseSession &fromDatabase, M5ObservationCycleTiming &fromTiming,
            const int fromCount) {
        ZigZagElliotObservationSnapshot *items[];
        if (ArrayResize(items, fromCount) != fromCount) {
            return;
        }

        for (int i = 0; i < fromCount; i++) {
            H1ElliotObservationQueueItem *item = this.snapshotQueue.At(i);
            if (item == NULL || item.observationSaved) {
                return;
            }

            items[i] = GetPointer(item.snapshot);
        }

        ulong started = GetMicrosecondCount();
        bool saved = fromDatabase.observationPersistenceService.saveM5Batch(items, fromDatabase.databaseRun.id);
        fromTiming.saveUs += GetMicrosecondCount() - started;
        if (!saved) {
            fromTiming.batchFailures++;
            return;
        }

        fromTiming.saves += fromCount;
        for (int i = 0; i < fromCount; i++) {
            H1ElliotObservationQueueItem *item = this.snapshotQueue.At(i);
            item.observationSaved = true;
        }
    }

    /**
     * 未保存の通常観測のみ現在のRunで保存する。M5は取得品質を含むSnapshotを渡す。
     */
    bool saveObservation(H1ElliotObservationQueueItem *fromItem, const long fromRunId,
            ObservationDatabaseSession &fromDatabase, M5ObservationCycleTiming &fromTiming, const bool fromM5) {
        if (fromItem.observationSaved) {
            return true;
        }

        fromItem.snapshot.observation.runId = fromRunId;
        if (!fromM5) {
            return fromDatabase.observationPersistenceService.saveSnapshot(
                fromItem.snapshot.observation, fromItem.snapshot.timeFrames
            );
        }

        ulong saveStart = GetMicrosecondCount();
        bool isSaved = fromDatabase.observationPersistenceService.saveSnapshot(fromItem.snapshot);
        fromTiming.saveUs += GetMicrosecondCount() - saveStart;
        fromTiming.saves++;

        return isSaved;
    }

    /**
     * 失敗した先頭の観測とRunを維持し、次のDB接続時刻を設定する。
     */
    void scheduleSnapshotRetry(H1ElliotObservationQueueItem *fromItem, ObservationSymbolState &fromSymbols,
            ObservationDatabaseSession &fromDatabase, const datetime fromLocalTime,
            const ObservationRunSettings &fromSettings) {
        fromItem.retryCount++;
        fromSymbols.markSaveRetry(fromItem.symbolName, fromItem.retryCount);

        fromDatabase.lastDatabaseMessage = "DB保存失敗、再接続待ち";
        fromDatabase.releaseDatabase(false);
        fromDatabase.nextDatabaseRetryTime = fromLocalTime + fromSettings.databaseRetrySeconds;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_SNAPSHOT_WRITER_MQH
