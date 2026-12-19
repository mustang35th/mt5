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
     * FIFO先頭からSnapshotを直列保存する。
     *
     * 1件でも失敗した場合は順序を維持して停止し、DB接続を再初期化する。
     */
    void drainSnapshotQueue(
        ObservationDatabaseSession &fromDatabase,
        ObservationSymbolState &fromSymbols,
        M5ObservationCycleTiming &fromTiming,
        const ObservationRunSettings &fromSettings,
        Logger &fromLogger,
        H1ElliotObservationAllStatus &fromStatus,
        ObservationCorrectionWriter &fromCorrections,
        const bool fromM5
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

        while (this.snapshotQueue.Total() > 0) {
            H1ElliotObservationQueueItem *queueItem =
                this.snapshotQueue.At(0);

            if (queueItem == NULL) {
                this.snapshotQueue.Delete(0);
                continue;
            }

            long expectedRunId = fromDatabase.databaseRun.id;
            if (!queueItem.observationSaved) {
                queueItem.snapshot.observation.runId = expectedRunId;
            }

            bool isSaved = queueItem.observationSaved;
            if (!isSaved && fromM5) {
                ulong saveStart = GetMicrosecondCount();
                isSaved = fromDatabase.observationPersistenceService.saveSnapshot(queueItem.snapshot);
                fromTiming.saveUs += GetMicrosecondCount() - saveStart;
                fromTiming.saves++;
            } else if (!isSaved) {
                isSaved = fromDatabase.observationPersistenceService.saveSnapshot(
                    queueItem.snapshot.observation,
                    queueItem.snapshot.timeFrames
                );
            }

            if (!isSaved) {
                queueItem.retryCount++;
                int stateIndex = fromSymbols.findSymbolIndex(
                    queueItem.symbolName
                );

                if (stateIndex >= 0) {
                    fromSymbols.symbolRetryCounts[stateIndex] =
                        queueItem.retryCount;
                    fromSymbols.setSymbolStatus(
                        stateIndex,
                        "DB",
                        "DB保存を再試行"
                    );
                }

                fromDatabase.lastDatabaseMessage = "DB保存失敗、再接続待ち";
                fromDatabase.releaseDatabase(false);
                fromDatabase.nextDatabaseRetryTime =
                    localTime + fromSettings.databaseRetrySeconds;

                return;
            }

            queueItem.observationSaved = true;

            int stateIndex = fromSymbols.findSymbolIndex(queueItem.symbolName);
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
                        this.formatDateTime(queueItem.anchorBarTime),
                        expectedRunId,
                        queueItem.snapshot.observation.runId
                    )
                );
            }

            if (stateIndex >= 0) {
                if (fromSymbols.symbolQueuedCounts[stateIndex] > 0) {
                    fromSymbols.symbolQueuedCounts[stateIndex]--;
                }

                fromSymbols.lastSavedH1BarTimes[stateIndex] =
                    queueItem.anchorBarTime;
                fromSymbols.symbolRetryCounts[stateIndex] = 0;

                if (fromSymbols.symbolQueuedCounts[stateIndex] > 0) {
                    fromSymbols.setSymbolStatus(
                        stateIndex,
                        "DB",
                        "後続Snapshotを保存待ち"
                    );
                } else {
                    fromSymbols.setSymbolStatus(
                        stateIndex,
                        "OK",
                        savedMessage
                    );
                }
            }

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

#endif // MSTNG_ZZE_OBSERVATION_SNAPSHOT_WRITER_MQH
