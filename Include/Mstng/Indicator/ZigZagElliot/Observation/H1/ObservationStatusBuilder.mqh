//+------------------------------------------------------------------+
//|                                     ObservationStatusBuilder.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_STATUS_BUILDER_MQH
#define MSTNG_ZZE_OBSERVATION_STATUS_BUILDER_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\H1\H1ElliotObservationAllStatus.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationHistoryPreparation.mqh>
#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>

/**
 * 履歴の準備、事前分析、対象足の検出・分析・保存を区別して表示状態へ集計する。
 */
class ObservationStatusBuilder {
public:
    /**
     * 通貨ごとの状態を読み取り、保存開始前は対象足の各件数を0にする。
     */
    static void refreshSymbols(
        H1ElliotObservationAllStatus &fromStatus,
        const ObservationSymbolState &fromSymbols,
        const ObservationHistoryPreparation &fromHistory,
        const bool fromAllowed
    ) {
        fromStatus.targetCount = ArraySize(fromSymbols.symbolNames);
        fromStatus.historyReadyCount = 0;
        fromStatus.readyCount = fromSymbols.getReadyCount();
        fromStatus.detectedCount = getCurrentDetectedCount(fromSymbols, fromAllowed);
        fromStatus.analyzedCount = getCurrentAnalyzedCount(fromSymbols, fromAllowed);
        fromStatus.savedCount = getCurrentSavedCount(fromSymbols, fromAllowed);

        for (int i = 0; i < ArraySize(fromSymbols.symbolNames); i++) {
            fromStatus.symbolHistoryReady[i] = fromHistory.isReady(i)
                && fromSymbols.currentH1BarTimes[i] > 0;
            if (fromStatus.symbolHistoryReady[i]) {
                fromStatus.historyReadyCount++;
            }
            fromStatus.setSymbol(
                i,
                fromSymbols.symbolNames[i],
                fromSymbols.symbolStatusCodes[i],
                fromSymbols.currentH1BarTimes[i],
                fromSymbols.lastCapturedH1BarTimes[i],
                fromSymbols.lastSavedH1BarTimes[i],
                fromSymbols.symbolQueuedCounts[i],
                fromSymbols.symbolRetryCounts[i],
                fromSymbols.symbolMessages[i]
            );
        }
    }

private:
    /**
     * 現在集計H1を検出済みの通貨数を取得する。
     *
     * @return 検出済み通貨数
     */
    static int getCurrentDetectedCount(const ObservationSymbolState &fromSymbols, const bool fromAllowed) {
        if (!fromAllowed) {
            return 0;
        }

        int count = 0;

        for (int i = 0; i < ArraySize(fromSymbols.currentH1BarTimes); i++) {
            if (fromSymbols.currentBatchH1BarTime > 0
                    && fromSymbols.currentH1BarTimes[i]
                        == fromSymbols.currentBatchH1BarTime
                    && (fromSymbols.pendingAnalysisH1BarTimes[i]
                            == fromSymbols.currentBatchH1BarTime
                        || fromSymbols.lastCapturedH1BarTimes[i]
                            == fromSymbols.currentBatchH1BarTime
                        || fromSymbols.lastSavedH1BarTimes[i]
                            == fromSymbols.currentBatchH1BarTime)) {
                count++;
            }
        }

        return count;
    }

    /**
     * 現在集計H1のSnapshot生成済み通貨数を取得する。
     *
     * @return 分析成功通貨数
     */
    static int getCurrentAnalyzedCount(const ObservationSymbolState &fromSymbols, const bool fromAllowed) {
        if (!fromAllowed) {
            return 0;
        }

        int count = 0;

        for (int i = 0; i < ArraySize(fromSymbols.lastCapturedH1BarTimes); i++) {
            if (fromSymbols.currentBatchH1BarTime > 0
                    && fromSymbols.lastCapturedH1BarTimes[i]
                        == fromSymbols.currentBatchH1BarTime) {
                count++;
            }
        }

        return count;
    }

    /**
     * 現在集計H1のDB保存済み通貨数を取得する。
     *
     * @return 保存成功通貨数
     */
    static int getCurrentSavedCount(const ObservationSymbolState &fromSymbols, const bool fromAllowed) {
        if (!fromAllowed) {
            return 0;
        }

        int count = 0;

        for (int i = 0; i < ArraySize(fromSymbols.lastSavedH1BarTimes); i++) {
            if (fromSymbols.currentBatchH1BarTime > 0
                    && fromSymbols.lastSavedH1BarTimes[i]
                        == fromSymbols.currentBatchH1BarTime) {
                count++;
            }
        }

        return count;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_STATUS_BUILDER_MQH
