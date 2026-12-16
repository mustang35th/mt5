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
 * 1回の履歴確認で得た全体の準備状態と、最も達成率の低い時間足の本数。
 * 比較には制限後の本数、ログには取得したままの本数を使う。
 */
struct ElliotHistoryWarmUpResult {
    /** 全時間足で必要本数を満たす場合true。 */
    bool isReady;

    /** 最低達成率の時間足。 */
    ENUM_TIMEFRAMES bottleneckTimeFrame;

    /** 最低達成足の進捗計算用の本数。 */
    int progressBars;

    /** 最低達成足の実際の取得本数。 */
    int availableBars;

    /** 最低達成足の必要本数。 */
    int requiredBars;

    /**
     * 時間足の集計前に初期状態へ戻す。
     */
    void reset() {
        this.isReady = true;
        this.bottleneckTimeFrame = PERIOD_CURRENT;
        this.progressBars = 0;
        this.availableBars = 0;
        this.requiredBars = 0;
    }

    /**
     * 各時間足の取得結果を集計する。同率の場合は最初の時間足を維持する。
     */
    void record(const ENUM_TIMEFRAMES fromTimeFrame, const int fromAvailableBars, const int fromRequiredBars) {
        if (fromAvailableBars < fromRequiredBars) {
            this.isReady = false;
        }

        int barsForProgress = this.getProgressBars(fromAvailableBars, fromRequiredBars);
        if (this.bottleneckTimeFrame != PERIOD_CURRENT && !this.hasLowerProgress(barsForProgress, fromRequiredBars)) {
            return;
        }

        this.bottleneckTimeFrame = fromTimeFrame;
        this.progressBars = barsForProgress;
        this.availableBars = fromAvailableBars;
        this.requiredBars = fromRequiredBars;
    }

    /**
     * 最低達成足の比率を整数パーセントに換算する。
     */
    int getOverallProgress() const {
        if (this.requiredBars <= 0) {
            return 100;
        }

        return this.progressBars * 100 / this.requiredBars;
    }

private:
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
     * 整数パーセントへ丸める前の達成率で比較する。
     */
    bool hasLowerProgress(const int fromProgressBars, const int fromRequiredBars) {
        return (long)fromProgressBars * this.requiredBars < (long)this.progressBars * fromRequiredBars;
    }
};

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
        ElliotHistoryWarmUpResult result;
        result.reset();

        int availableBarsByTimeFrame[];
        ArrayResize(availableBarsByTimeFrame, total);

        for (int i = 0; i < total; i++) {
            ENUM_TIMEFRAMES timeFrame = fromTimeFrames[i];
            int requiredBars = this.getRequiredAnalysisBars(timeFrame);
            int availableBars = Bars(fromSymbolName, timeFrame);
            availableBarsByTimeFrame[i] = availableBars;
            result.record(timeFrame, availableBars, requiredBars);
        }

        int overallProgress = result.getOverallProgress();
        if (overallProgress != this.lastAnalysisWarmUpProgress) {
            this.reportProgress(fromLogger, fromTimeFrames, availableBarsByTimeFrame, result);
            this.lastAnalysisWarmUpProgress = overallProgress;
        }

        return result.isReady;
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
     * 判定時の本数を再利用し、ツールボックス用の要約と診断ログを組み立てる。
     */
    void reportProgress(Logger &fromLogger, const ENUM_TIMEFRAMES &fromTimeFrames[],
            const int &fromAvailable[], const ElliotHistoryWarmUpResult &fromResult) {
        string barDetails = this.buildBarDetails(fromTimeFrames, fromAvailable, !fromResult.isReady);
        this.warmUpDetails = this.buildProgressSummary(fromResult, barDetails);
        fromLogger.info("ZigZagElliotController::isTesterAnalysisHistoryReady",
            this.buildProgressLog(fromResult, barDetails));
    }

    /**
     * 準備中は不足足だけ、完了時は全時間足の取得本数を分析順に並べる。
     */
    string buildBarDetails(const ENUM_TIMEFRAMES &fromTimeFrames[], const int &fromAvailable[],
            const bool fromOnlyInsufficient) {
        string details = "";
        for (int i = 0; i < ArraySize(fromTimeFrames); i++) {
            ENUM_TIMEFRAMES timeFrame = fromTimeFrames[i];
            int requiredBars = this.getRequiredAnalysisBars(timeFrame);
            if (fromOnlyInsufficient && fromAvailable[i] >= requiredBars) {
                continue;
            }

            if (details != "") {
                details += ", ";
            }

            details += StringFormat("%s:%d/%d", TimeUtil::convertTimeFrameToString(timeFrame),
                fromAvailable[i], requiredBars);
        }

        return details;
    }

    /**
     * ツールボックスの要約用に準備率と最低達成足を整形する。完了時の不足欄は空にする。
     */
    string buildProgressSummary(const ElliotHistoryWarmUpResult &fromResult, const string fromBarDetails) {
        string insufficientDetails = "";
        if (!fromResult.isReady) {
            insufficientDetails = fromBarDetails;
        }

        return StringFormat("履歴準備率=%d%% | 最低達成足=%s %d/%d | 不足=%s",
            fromResult.getOverallProgress(), TimeUtil::convertTimeFrameToString(fromResult.bottleneckTimeFrame),
            fromResult.availableBars, fromResult.requiredBars, insufficientDetails);
    }

    /**
     * 準備中と完了時の診断ログに同じ確認時点の本数を使う。
     */
    string buildProgressLog(const ElliotHistoryWarmUpResult &fromResult, const string fromBarDetails) {
        string simulatedTime = TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES);
        if (fromResult.isReady) {
            return StringFormat("tester analysis history warm-up completed. simulatedTime=%s progress=100%% bars=%s",
                simulatedTime, fromBarDetails);
        }

        return StringFormat(
            "tester analysis history warm-up progress. simulatedTime=%s progress=%d%% bottleneck=%s bars=%d/%d insufficient=%s",
            simulatedTime, fromResult.getOverallProgress(), TimeUtil::convertTimeFrameToString(fromResult.bottleneckTimeFrame),
            fromResult.availableBars, fromResult.requiredBars, fromBarDetails);
    }
};

#endif // MSTNG_INDICATOR_ELLIOT_HISTORY_WARM_UP_PROGRESS_MQH
