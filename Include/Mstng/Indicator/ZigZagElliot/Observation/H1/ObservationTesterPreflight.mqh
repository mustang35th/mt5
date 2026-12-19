//+------------------------------------------------------------------+
//|                                   ObservationTesterPreflight.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_OBSERVATION_TESTER_PREFLIGHT_MQH
#define MSTNG_ZZE_OBSERVATION_TESTER_PREFLIGHT_MQH

#include <Mstng\Indicator\ZigZagElliot\Observation\H1\ObservationSymbolState.mqh>

/**
 * 保存開始前の通貨別の事前分析を準備する。全通貨の保存可否はObservationTesterSaveGateが判定する。
 */
class ObservationTesterPreflight {
public:
    /**
     * 保存開始前は初回成功後に足だけを追従し、開始時刻以降は同一足での成功を確認する。
     *
     * @param fromSymbols 通貨別状態
     * @param fromIndex 対象通貨インデックス
     * @param fromCurrentH1BarTime 現在の観測足開始時刻
     * @param fromSaveStartTime 保存開始時刻
     * @param fromSeriesReady 今回の履歴準備結果
     * @return 保存せずに事前分析を実行する場合true
     */
    static bool preparePreflight(
        ObservationSymbolState &fromSymbols,
        const int fromIndex,
        const datetime fromCurrentH1BarTime,
        const datetime fromSaveStartTime,
        const bool fromSeriesReady
    ) {
        if (!fromSeriesReady) {
            fromSymbols.analysisReadyFlags[fromIndex] = false;
            fromSymbols.testerPreflightH1BarTimes[fromIndex] = 0;
            fromSymbols.lastDetectedH1BarTimes[fromIndex] = fromCurrentH1BarTime;
            fromSymbols.pendingAnalysisH1BarTimes[fromIndex] = 0;
            fromSymbols.setSymbolStatus(fromIndex, "RETRY", "TESTER履歴を準備中");

            return false;
        }

        bool saveStartReached =
            fromCurrentH1BarTime
                >= fromSaveStartTime;

        if (!saveStartReached
                && fromSymbols.analysisReadyFlags[fromIndex]) {
            fromSymbols.lastDetectedH1BarTimes[fromIndex] =
                fromCurrentH1BarTime;
            fromSymbols.pendingAnalysisH1BarTimes[fromIndex] = 0;
            fromSymbols.symbolRetryCounts[fromIndex] = 0;
            fromSymbols.setSymbolStatus(
                fromIndex,
                "WAIT",
                "TESTER保存開始前ウォームアップ"
            );

            return false;
        }

        if (fromSymbols.lastDetectedH1BarTimes[fromIndex]
                != fromCurrentH1BarTime) {
            fromSymbols.lastDetectedH1BarTimes[fromIndex] =
                fromCurrentH1BarTime;
            fromSymbols.pendingAnalysisH1BarTimes[fromIndex] =
                fromCurrentH1BarTime;
            fromSymbols.symbolRetryCounts[fromIndex] = 0;
        }

        if (saveStartReached
                && fromSymbols.testerPreflightH1BarTimes[fromIndex]
                    != fromCurrentH1BarTime) {
            fromSymbols.analysisReadyFlags[fromIndex] = false;
        }

        if (fromSymbols.analysisReadyFlags[fromIndex]
                && (!saveStartReached
                    || fromSymbols.testerPreflightH1BarTimes[fromIndex]
                        == fromCurrentH1BarTime)) {
            fromSymbols.pendingAnalysisH1BarTimes[fromIndex] = 0;
            fromSymbols.symbolRetryCounts[fromIndex] = 0;
            fromSymbols.setSymbolStatus(
                fromIndex,
                "WAIT",
                "全通貨のTESTER事前分析成功待ち"
            );

            return false;
        }

        if (fromSymbols.testerPreflightAttemptH1BarTimes[fromIndex]
                == fromCurrentH1BarTime) {
            fromSymbols.pendingAnalysisH1BarTimes[fromIndex] = 0;
            fromSymbols.setSymbolStatus(
                fromIndex,
                "RETRY",
                "次のH1でTESTER事前分析を再試行"
            );

            return false;
        }

        if (fromSymbols.pendingAnalysisH1BarTimes[fromIndex] <= 0) {
            fromSymbols.pendingAnalysisH1BarTimes[fromIndex] =
                fromCurrentH1BarTime;
        }
        fromSymbols.testerPreflightAttemptH1BarTimes[fromIndex] =
            fromCurrentH1BarTime;

        return true;
    }
};

#endif // MSTNG_ZZE_OBSERVATION_TESTER_PREFLIGHT_MQH
