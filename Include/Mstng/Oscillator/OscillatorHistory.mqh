//+------------------------------------------------------------------+
//|                                            OscillatorHistory.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_OSCILLATOR_HISTORY_MQH
#define MSTNG_OSCILLATOR_HISTORY_MQH

#include <Mstng\Common\MarketContext.mqh>

/**
 * オシレーターの更新1回に限り、同じ銘柄・時間足の履歴本数と先頭時刻を管理する。
 */
class OscillatorHistory {
public:
    /**
     * 未指定のときだけ履歴本数を取得し、取得済みの0本は履歴不足として維持する。
     */
    static int resolveBars(const MarketContext &fromMarketContext, const int fromAvailableBars) {
        if (fromAvailableBars >= 0) {
            return fromAvailableBars;
        }

        return Bars(fromMarketContext.symbolName, fromMarketContext.timeFrame);
    }

    /**
     * 更新開始時の履歴を記録し、各指標で共有する本数を返す。
     * 同じ分析で取得した時系列があれば先頭時刻を再利用する。
     */
    int capture(const MarketContext &fromMarketContext, const MqlRates &fromRates[]) {
        this.availableBars = Bars(fromMarketContext.symbolName, fromMarketContext.timeFrame);
        if (ArraySize(fromRates) > 0 && ArrayGetAsSeries(fromRates)) {
            this.barTime = fromRates[0].time;
        } else {
            this.barTime = iTime(fromMarketContext.symbolName, fromMarketContext.timeFrame, 0);
        }

        return this.availableBars;
    }

    /**
     * 更新中の履歴追加と、最大バー数到達後に本数の変わらない新足を検出する。
     */
    bool isUnchanged(const MarketContext &fromMarketContext) const {
        return this.availableBars == Bars(fromMarketContext.symbolName, fromMarketContext.timeFrame)
            && this.barTime > 0 && this.barTime == iTime(fromMarketContext.symbolName, fromMarketContext.timeFrame, 0);
    }

private:
    /** 更新開始時の履歴本数。 */
    int availableBars;

    /** OHLCの先頭足、または単独更新時の現在足の時刻。 */
    datetime barTime;
};

#endif // MSTNG_OSCILLATOR_HISTORY_MQH
