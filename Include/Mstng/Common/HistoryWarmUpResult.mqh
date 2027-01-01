//+------------------------------------------------------------------+
//|                                          HistoryWarmUpResult.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_HISTORY_WARM_UP_RESULT_MQH
#define MSTNG_HISTORY_WARM_UP_RESULT_MQH

/**
 * 1回の履歴確認で得た全体の準備状態と、最も達成率の低い時間足の本数。
 * 比較には制限後の本数、ログには取得したままの本数を使う。
 */
struct HistoryWarmUpResult {
    /** 全時間足で必要本数を満たす場合true。 */
    bool isReady;

    /** 複数銘柄を調べる場合の最低達成率の銘柄。 */
    string bottleneckSymbol;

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
        this.bottleneckSymbol = "";
        this.bottleneckTimeFrame = PERIOD_CURRENT;
        this.progressBars = 0;
        this.availableBars = 0;
        this.requiredBars = 0;
    }

    /**
     * 各時間足の取得結果を集計する。同率の場合は最初の時間足を維持する。
     */
    void record(const ENUM_TIMEFRAMES fromTimeFrame, const int fromAvailableBars, const int fromRequiredBars,
            const string fromSymbol = "") {
        if (fromAvailableBars < fromRequiredBars) {
            this.isReady = false;
        }

        int barsForProgress = this.getProgressBars(fromAvailableBars, fromRequiredBars);
        if (this.bottleneckTimeFrame != PERIOD_CURRENT && !this.hasLowerProgress(barsForProgress, fromRequiredBars)) {
            return;
        }

        this.bottleneckSymbol = fromSymbol;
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

#endif // MSTNG_HISTORY_WARM_UP_RESULT_MQH
