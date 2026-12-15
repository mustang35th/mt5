//+------------------------------------------------------------------+
//|                                  ElliotHistoryWarmUpProgress.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ELLIOT_HISTORY_WARM_UP_PROGRESS_MQH
#define MSTNG_INDICATOR_ELLIOT_HISTORY_WARM_UP_PROGRESS_MQH

#include <Mstng\Log\Logger.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * テスターの時間足別必要本数と準備率を計算し、進捗が変わった時だけ通知する。
 * 価格系列の同期が完了してから呼び出し、インジケーターの計算完了は判定しない。
 */
class ElliotHistoryWarmUpProgress {
public:
    /**
     * 初回確認前の状態に戻す。
     */
    void reset() {
        this.lastAnalysisWarmUpProgress = -1;
        this.warmUpDetails = "必要本数を確認中";
    }

    /**
     * 最後の確認で必要本数に達していない場合trueを返す。
     */
    bool isWarmingUp() const {
        return this.lastAnalysisWarmUpProgress < 100;
    }

    /**
     * 追加の履歴取得を行わず前回の要約を返す。
     */
    string getProgressDetails() const {
        return this.warmUpDetails;
    }

    /**
     * 各時間足の価格バー数を一度ずつ取得し、全時間足で十分な場合trueを返す。
     * 最低達成足は整数パーセントに丸める前の比率で比較する。
     */
    bool update(const string fromSymbolName, const ENUM_TIMEFRAMES &fromTimeFrames[], Logger &fromLogger) {
        int total = ArraySize(fromTimeFrames);
        bool isReady = true;
        int overallProgress = 100;
        ENUM_TIMEFRAMES bottleneckTimeFrame = PERIOD_CURRENT;
        int bottleneckProgressBars = 0;
        int bottleneckAvailableBars = 0;
        int bottleneckRequiredBars = 0;
        int availableBarsByTimeFrame[];
        ArrayResize(availableBarsByTimeFrame, total);

        for (int i = 0; i < total; i++) {
            ENUM_TIMEFRAMES timeFrame = fromTimeFrames[i];
            int requiredBars = this.getRequiredAnalysisBars(timeFrame);
            int availableBars = Bars(fromSymbolName, timeFrame);
            availableBarsByTimeFrame[i] = availableBars;
            int progressBars = this.getProgressBars(availableBars, requiredBars);

            if (bottleneckTimeFrame == PERIOD_CURRENT
                    || this.hasLowerProgress(progressBars, requiredBars, bottleneckProgressBars, bottleneckRequiredBars)) {
                bottleneckTimeFrame = timeFrame;
                bottleneckProgressBars = progressBars;
                bottleneckAvailableBars = availableBars;
                bottleneckRequiredBars = requiredBars;
            }

            if (availableBars < requiredBars) {
                isReady = false;
            }
        }

        // 最低達成足を確定してから整数パーセントに換算する。
        if (bottleneckRequiredBars > 0) {
            overallProgress = bottleneckProgressBars * 100 / bottleneckRequiredBars;
        }

        if (overallProgress != this.lastAnalysisWarmUpProgress) {
            this.reportProgress(fromLogger, fromTimeFrames, availableBarsByTimeFrame, isReady,
                overallProgress, bottleneckTimeFrame, bottleneckAvailableBars, bottleneckRequiredBars);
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

    /** 直近の必要本数確認で得た進捗の要約。 */
    string warmUpDetails;

    /** 最後に通知したテスター分析履歴の進捗率。 */
    int lastAnalysisWarmUpProgress;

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
     * 進捗計算だけに使う本数を0から必要本数までに制限する。診断には実際の取得本数を残す。
     */
    int getProgressBars(const int fromAvailableBars, const int fromRequiredBars) {
        if (fromAvailableBars < 0) {
            return 0;
        }

        if (fromAvailableBars > fromRequiredBars) {
            return fromRequiredBars;
        }

        return fromAvailableBars;
    }

    /**
     * 丸め前の達成率を比較する。同率の場合は先に確認した時間足を維持する。
     */
    bool hasLowerProgress(const int fromProgressBars, const int fromRequiredBars,
            const int fromLowestBars, const int fromLowestRequiredBars) {
        return (long)fromProgressBars * fromLowestRequiredBars < (long)fromLowestBars * fromRequiredBars;
    }

    /**
     * 判定時の本数を再利用し、ツールボックス用の要約と診断ログを組み立てる。
     */
    void reportProgress(Logger &fromLogger, const ENUM_TIMEFRAMES &fromTimeFrames[],
            const int &fromAvailable[], const bool fromIsReady, const int fromOverallProgress,
            const ENUM_TIMEFRAMES fromBottleneckTimeFrame, const int fromBottleneckAvailableBars,
            const int fromBottleneckRequiredBars) {
        string insufficientDetails = "";
        string allBarDetails = "";

        for (int i = 0; i < ArraySize(fromTimeFrames); i++) {
            ENUM_TIMEFRAMES timeFrame = fromTimeFrames[i];
            int requiredBars = this.getRequiredAnalysisBars(timeFrame);
            int availableBars = fromAvailable[i];
            string barDetails = StringFormat(
                "%s:%d/%d",
                TimeUtil::convertTimeFrameToString(timeFrame),
                availableBars,
                requiredBars
            );

            if (allBarDetails != "") {
                allBarDetails += ", ";
            }

            allBarDetails += barDetails;

            if (availableBars < requiredBars) {
                if (insufficientDetails != "") {
                    insufficientDetails += ", ";
                }

                insufficientDetails += barDetails;
            }
        }

        this.warmUpDetails = StringFormat("履歴準備率=%d%% | 最低達成足=%s %d/%d | 不足=%s",
            fromOverallProgress, TimeUtil::convertTimeFrameToString(fromBottleneckTimeFrame),
            fromBottleneckAvailableBars, fromBottleneckRequiredBars, insufficientDetails);

        if (fromIsReady) {
            fromLogger.info(
                "ZigZagElliotController::isTesterAnalysisHistoryReady",
                StringFormat(
                    "tester analysis history warm-up completed. simulatedTime=%s progress=100%% bars=%s",
                    TimeToString(
                        TimeCurrent(),
                        TIME_DATE | TIME_MINUTES
                    ),
                    allBarDetails
                )
            );
        } else {
            fromLogger.info(
                "ZigZagElliotController::isTesterAnalysisHistoryReady",
                StringFormat(
                    "tester analysis history warm-up progress. simulatedTime=%s progress=%d%% bottleneck=%s bars=%d/%d insufficient=%s",
                    TimeToString(
                        TimeCurrent(),
                        TIME_DATE | TIME_MINUTES
                    ),
                    fromOverallProgress,
                    TimeUtil::convertTimeFrameToString(
                        fromBottleneckTimeFrame
                    ),
                    fromBottleneckAvailableBars,
                    fromBottleneckRequiredBars,
                    insufficientDetails
                )
            );
        }
    }
};

#endif // MSTNG_INDICATOR_ELLIOT_HISTORY_WARM_UP_PROGRESS_MQH
