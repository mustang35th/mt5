//+------------------------------------------------------------------+
//|                                      ZigZagElliotListHistory.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_HISTORY_MQH
#define MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_HISTORY_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Constant\SymbolNameInfoAll.mqh>
#include <Mstng\Elliot\ElliotTimeFrameRange.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\TimeUtil.mqh>
#include <Mstng\Util\WarmUpSeriesUtil.mqh>

/**
 * List版の価格履歴を準備し、テスターの同期待ちと必要本数の充足を確認する。
 */
class ZigZagElliotListHistory {
public:
    /**
     * 分析時間足を列挙し、テスターでの確認順を決定する。
     */
    bool initialize(ENUM_TIMEFRAMES fromTimeFrame, bool fromEnabled) {
        this.reset();
        this.displayTimeFrame = fromTimeFrame;
        this.testerHistoryWarmUpEnabled = fromEnabled;
        if (!ElliotTimeFrameRange::build(PERIOD_MN1, fromTimeFrame, this.analysisTimeFrames)) {
            return false;
        }

        this.buildHistoryWarmUpTimeFrames();

        return true;
    }

    /**
     * 履歴準備の進捗と時間足配列を破棄する。
     */
    void reset() {
        this.testerHistoryWarmUpEnabled = false;
        this.lastTesterWarmUpCheckBarTime = 0;
        this.testerWarmUpCheckCount = 0;
        this.lastAnalysisWarmUpProgress = -1;
        ArrayResize(this.analysisTimeFrames, 0);
        ArrayResize(this.historyWarmUpTimeFrames, 0);
    }

    /**
     * 対象シンボルの価格系列を非同期取得対象へ登録する。
     *
     * @param fromSymbols 対象銘柄一覧。
     * @param fromLogger 履歴取得時のエラー出力先。
     */
    void warmUpTargetSymbols(SymbolNameInfoAll *fromSymbols, Logger &fromLogger) {
        int total = fromSymbols.size();

        for (int i = 0; i < total; i++) {
            SymbolNameInfo *info = fromSymbols.getSymbolNameInfo(i);

            if (info == NULL || !info.isTarget) {
                continue;
            }

            if (!SymbolSelect(info.symbolName, true)) {
                fromLogger.error(
                    __FUNCTION__,
                    StringFormat(
                        "SymbolSelect failed symbol=%s error=%d",
                        info.symbolName,
                        GetLastError()
                    )
                );
            }

            MarketContext symbolContext(
                info.symbolName,
                this.displayTimeFrame
            );
            WarmUpSeriesUtil::warmUp(
                symbolContext,
                this.historyWarmUpTimeFrames,
                500
            );
        }
    }

    /**
     * 全対象シンボルのテスター分析履歴が準備済みか判定する。
     *
     * 価格系列を同期した後、全シンボル・全分析時間足のうち最も低い
     * 達成率を進捗率として、変化した場合だけINFOへ出力する。
     * インジケーターハンドルの計算完了は既存CopyBuffer再試行へ委ねる。
     *
     * @param fromCurrentBarTime 現在の更新基準足バー時刻
     * @return 全対象シンボルの価格履歴が十分な場合true
     */
    bool isTesterAnalysisHistoryReady(datetime fromCurrentBarTime, SymbolNameInfoAll *fromSymbols, Logger &fromLogger) {
        if (!this.testerHistoryWarmUpEnabled) {
            return true;
        }

        if (this.lastAnalysisWarmUpProgress == 100) {
            return true;
        }

        if (this.lastTesterWarmUpCheckBarTime == fromCurrentBarTime) {
            return false;
        }

        if (fromSymbols == NULL
                || ArraySize(this.analysisTimeFrames) == 0
                || ArraySize(this.historyWarmUpTimeFrames)
                    != ArraySize(this.analysisTimeFrames)) {
            return false;
        }

        this.testerWarmUpCheckCount++;
        bool heartbeatRequired =
            this.testerWarmUpCheckCount % 30 == 0;

        bool isSeriesReady = true;
        string firstPendingSymbol = "";
        ENUM_TIMEFRAMES firstPendingTimeFrame = PERIOD_CURRENT;
        int symbolTotal = fromSymbols.size();
        int warmUpTimeFrameTotal =
            ArraySize(this.historyWarmUpTimeFrames);
        int synchronizedSeries = 0;
        int synchronizationSeriesTotal = 0;

        for (int i = 0; i < symbolTotal; i++) {
            SymbolNameInfo *info =
                fromSymbols.getSymbolNameInfo(i);

            if (info == NULL || !info.isTarget) {
                continue;
            }

            ENUM_TIMEFRAMES pendingTimeFrames[];
            ArrayResize(pendingTimeFrames, 0);

            for (int j = 0; j < warmUpTimeFrameTotal; j++) {
                ENUM_TIMEFRAMES timeFrame =
                    this.historyWarmUpTimeFrames[j];
                synchronizationSeriesTotal++;

                if (WarmUpSeriesUtil::isSeriesSynchronized(
                    info.symbolName,
                    timeFrame
                )) {
                    synchronizedSeries++;
                    continue;
                }

                isSeriesReady = false;
                int pendingTotal = ArraySize(pendingTimeFrames);
                ArrayResize(pendingTimeFrames, pendingTotal + 1);
                pendingTimeFrames[pendingTotal] = timeFrame;

                if (firstPendingSymbol == "") {
                    firstPendingSymbol = info.symbolName;
                    firstPendingTimeFrame = timeFrame;
                }
            }

            if (ArraySize(pendingTimeFrames) > 0) {
                MarketContext symbolContext(
                    info.symbolName,
                    this.displayTimeFrame
                );
                WarmUpSeriesUtil::warmUp(
                    symbolContext,
                    pendingTimeFrames,
                    500
                );
            }
        }

        if (!isSeriesReady) {
            this.lastTesterWarmUpCheckBarTime = fromCurrentBarTime;

            if (this.lastAnalysisWarmUpProgress != -2
                    || heartbeatRequired) {
                fromLogger.info(
                    __FUNCTION__,
                    StringFormat(
                        "tester list history synchronization is in progress. simulatedTime=%s synchronizedSeries=%d/%d firstPending=%s,%s",
                        TimeToString(
                            fromCurrentBarTime,
                            TIME_DATE | TIME_MINUTES
                        ),
                        synchronizedSeries,
                        synchronizationSeriesTotal,
                        firstPendingSymbol,
                        TimeUtil::convertTimeFrameToString(
                            firstPendingTimeFrame
                        )
                    )
                );
                this.lastAnalysisWarmUpProgress = -2;
            }

            return false;
        }

        bool isReady = true;
        int overallProgress = 100;
        int totalSeries = 0;
        int readySeries = 0;
        string bottleneckSymbol = "";
        ENUM_TIMEFRAMES bottleneckTimeFrame = PERIOD_CURRENT;
        int bottleneckProgressBars = 0;
        int bottleneckAvailableBars = 0;
        int bottleneckRequiredBars = 1;

        for (int i = 0; i < symbolTotal; i++) {
            SymbolNameInfo *info =
                fromSymbols.getSymbolNameInfo(i);

            if (info == NULL || !info.isTarget) {
                continue;
            }

            for (int j = 0; j < warmUpTimeFrameTotal; j++) {
                ENUM_TIMEFRAMES timeFrame =
                    this.historyWarmUpTimeFrames[j];
                int requiredBars = this.getRequiredAnalysisBars(timeFrame);
                int availableBars = Bars(info.symbolName, timeFrame);
                int progressBars = availableBars;

                if (progressBars < 0) {
                    progressBars = 0;
                }

                if (progressBars > requiredBars) {
                    progressBars = requiredBars;
                }

                int timeFrameProgress = progressBars * 100 / requiredBars;
                totalSeries++;

                if (availableBars >= requiredBars) {
                    readySeries++;
                } else {
                    isReady = false;
                }

                if (bottleneckSymbol == ""
                        || (long)progressBars * bottleneckRequiredBars
                            < (long)bottleneckProgressBars * requiredBars) {
                    bottleneckSymbol = info.symbolName;
                    bottleneckTimeFrame = timeFrame;
                    bottleneckProgressBars = progressBars;
                    bottleneckAvailableBars = availableBars;
                    bottleneckRequiredBars = requiredBars;
                }

                if (timeFrameProgress < overallProgress) {
                    overallProgress = timeFrameProgress;
                }
            }
        }

        if (totalSeries == 0) {
            return false;
        }

        this.lastTesterWarmUpCheckBarTime = fromCurrentBarTime;

        if (overallProgress != this.lastAnalysisWarmUpProgress
                || heartbeatRequired) {
            if (isReady) {
                fromLogger.info(
                    __FUNCTION__,
                    StringFormat(
                        "tester list history warm-up completed. simulatedTime=%s progress=100%% readySeries=%d/%d",
                        TimeToString(
                            fromCurrentBarTime,
                            TIME_DATE | TIME_MINUTES
                        ),
                        readySeries,
                        totalSeries
                    )
                );
            } else {
                fromLogger.info(
                    __FUNCTION__,
                    StringFormat(
                        "tester list history warm-up progress. simulatedTime=%s progress=%d%% readySeries=%d/%d bottleneck=%s,%s bars=%d/%d",
                        TimeToString(
                            fromCurrentBarTime,
                            TIME_DATE | TIME_MINUTES
                        ),
                        overallProgress,
                        readySeries,
                        totalSeries,
                        bottleneckSymbol,
                        TimeUtil::convertTimeFrameToString(
                            bottleneckTimeFrame
                        ),
                        bottleneckAvailableBars,
                        bottleneckRequiredBars
                    )
                );
            }

            this.lastAnalysisWarmUpProgress = overallProgress;
        }

        return isReady;
    }

private:
    enum AnalysisWarmUpBarCount {
        /** MN1のEMA60現在値と前値を取得するための必要本数。 */
        monthlyAnalysisWarmUpBars = 61,
        /** W1以下のEMA200最大shiftに安全余裕を加えた必要本数。 */
        standardAnalysisWarmUpBars = 206
    };

    /** 一覧を表示する時間足。 */
    ENUM_TIMEFRAMES displayTimeFrame;

    /** テスター履歴ウォームアップゲートを使用する場合true。 */
    bool testerHistoryWarmUpEnabled;

    /** 最後にテスター履歴本数を確認した更新基準足のバー時刻。 */
    datetime lastTesterWarmUpCheckBarTime;

    /** テスター履歴を確認した更新基準足の本数。 */
    int testerWarmUpCheckCount;

    /** 最後に通知したテスター分析履歴の進捗率。 */
    int lastAnalysisWarmUpProgress;

    /** MN1から一覧基準足までの分析対象時間足。 */
    ENUM_TIMEFRAMES analysisTimeFrames[];

    /** 価格系列を取得要求する安全な参照順の時間足。 */
    ENUM_TIMEFRAMES historyWarmUpTimeFrames[];

    /**
     * 時間足ごとのテスター分析開始に必要な価格バー数を取得する。
     *
     * @param fromTimeFrame 判定対象の時間足
     * @return 分析開始に必要な価格バー数
     */
    int getRequiredAnalysisBars(ENUM_TIMEFRAMES fromTimeFrame) {
        if (fromTimeFrame == PERIOD_MN1) {
            return monthlyAnalysisWarmUpBars;
        }

        return standardAnalysisWarmUpBars;
    }

    /**
     * 価格系列を取得要求する時間足順を構築する。
     *
     * Open Pricesテスターでは一覧基準足を最初に参照し、そこから
     * 上位足へ進める。その他の実行では既存の分析順を維持する。
     */
    void buildHistoryWarmUpTimeFrames() {
        int total = ArraySize(this.analysisTimeFrames);
        ArrayResize(this.historyWarmUpTimeFrames, total);

        for (int i = 0; i < total; i++) {
            if (this.testerHistoryWarmUpEnabled) {
                this.historyWarmUpTimeFrames[i] =
                    this.analysisTimeFrames[total - i - 1];
            } else {
                this.historyWarmUpTimeFrames[i] =
                    this.analysisTimeFrames[i];
            }
        }
    }
};

#endif // MSTNG_ZZE_ZIG_ZAG_ELLIOT_LIST_HISTORY_MQH
