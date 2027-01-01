//+------------------------------------------------------------------+
//|                                  ElliotHistoryWarmUpProgress.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_INDICATOR_ELLIOT_HISTORY_WARM_UP_PROGRESS_MQH
#define MSTNG_INDICATOR_ELLIOT_HISTORY_WARM_UP_PROGRESS_MQH

#include <Mstng\Common\HistoryWarmUpResult.mqh>
#include <Mstng\Elliot\ElliotTimeFrameRange.mqh>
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
        HistoryWarmUpResult result;
        result.reset();

        int availableBarsByTimeFrame[];
        ArrayResize(availableBarsByTimeFrame, total);

        for (int i = 0; i < total; i++) {
            int availableBars = 0;
            recordSeries(result, fromSymbolName, fromTimeFrames[i], availableBars);
            availableBarsByTimeFrame[i] = availableBars;
        }

        int overallProgress = result.getOverallProgress();
        if (overallProgress != this.lastAnalysisWarmUpProgress) {
            this.reportProgress(fromLogger, fromTimeFrames, availableBarsByTimeFrame, result);
            this.lastAnalysisWarmUpProgress = overallProgress;
        }

        return result.isReady;
    }

    /**
     * 1系列の取得本数を集計し、必要本数を満たしたか返す。List版は最低達成率の銘柄も記録する。
     */
    static bool recordSeries(HistoryWarmUpResult &fromResult, const string fromSymbolName,
            const ENUM_TIMEFRAMES fromTimeFrame, int &fromAvailableBars, const bool fromRecordSymbol = false) {
        int requiredBars = ElliotTimeFrameRange::requiredBars(fromTimeFrame);
        fromAvailableBars = Bars(fromSymbolName, fromTimeFrame);
        string symbolName = "";
        if (fromRecordSymbol) {
            symbolName = fromSymbolName;
        }

        fromResult.record(fromTimeFrame, fromAvailableBars, requiredBars, symbolName);

        return fromAvailableBars >= requiredBars;
    }

private:
    /** 直近の必要本数確認で得た進捗の要約。 */
    string warmUpDetails;

    /** 最後に通知したテスター分析履歴の進捗率。 */
    int lastAnalysisWarmUpProgress;

    /**
     * 判定時の本数を再利用し、ツールボックス用の要約と診断ログを組み立てる。
     */
    void reportProgress(Logger &fromLogger, const ENUM_TIMEFRAMES &fromTimeFrames[],
            const int &fromAvailable[], const HistoryWarmUpResult &fromResult) {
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
            int requiredBars = ElliotTimeFrameRange::requiredBars(timeFrame);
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
    string buildProgressSummary(const HistoryWarmUpResult &fromResult, const string fromBarDetails) {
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
    string buildProgressLog(const HistoryWarmUpResult &fromResult, const string fromBarDetails) {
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
