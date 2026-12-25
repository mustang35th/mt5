//+------------------------------------------------------------------+
//|                                        PriceMovementAnalyzer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ANALYSIS_PRICE_MOVEMENT_ANALYZER_MQH
#define MSTNG_ANALYSIS_PRICE_MOVEMENT_ANALYZER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Oscillator\AverageTrueRange.mqh>
#include <Mstng\Oscillator\PriceMovementInfo.mqh>
#include <Mstng\Util\RateUtil.mqh>

/**
 * 直近3本の確定足の平均高安差を、その直前のATR14と比較する。
 * 現在スプレッドとの倍率は補助情報として保持する。
 */
class PriceMovementAnalyzer {
public:
    /**
     * 値動きの計算方式をアラート実行情報へ保存するための文字列を取得する。
     *
     * @return 計算バージョン、確定足本数、ATR参照位置と分類閾値。
     */
    static string getCalculationProfileText() {
        return "priceMovementVersion=PRICE_MOVEMENT_V1"
            + "|priceMovementRecentBars=" + IntegerToString(getRecentBars())
            + "|priceMovementAtrPeriod=" + IntegerToString(ZigZagElliotAnalysisProfile::getAtrPeriod())
            + "|priceMovementReferenceShift=" + IntegerToString(getReferenceShift())
            + "|priceMovementCalmUpperRatio=" + DoubleToString(getCalmUpperRatio(), 1)
            + "|priceMovementActiveLowerRatio=" + DoubleToString(getActiveLowerRatio(), 1);
    }

    /**
     * 現在足と値動き判定用の確定足を一括取得する本数を返す。
     */
    static int getRequiredRateCount() {
        return getReferenceShift() + 1;
    }

    /**
     * 対象時間足の値動きを計算する。
     *
     * @param fromMarketContext 対象銘柄と時間足。
     * @param fromHandlePool 既存のATR14ハンドルプール。
     * @param fromResult 計算結果。失敗時は判定不能。
     * @return 値幅とATRの比較が成功した場合true。
     */
    bool update(
        MarketContext &fromMarketContext,
        AverageTrueRangeHandlePool *fromHandlePool,
        PriceMovementInfo &fromResult
    ) {
        MqlRates empty[];

        return this.update(fromMarketContext, fromHandlePool, fromResult, empty);
    }

    /**
     * 同じ分析で取得した現在足からの価格系列を利用し、不足時は従来の確定足を取得する。
     */
    bool update(MarketContext &fromMarketContext, AverageTrueRangeHandlePool *fromHandlePool,
            PriceMovementInfo &fromResult, const MqlRates &fromRates[]) {
        fromResult.resetValues();

        if (fromHandlePool == NULL) {
            return false;
        }

        double pipSize = RateUtil::getPoint(fromMarketContext)
            * RateUtil::getPipInPoints(fromMarketContext);
        if (!MathIsValidNumber(pipSize) || pipSize <= 0.0) {
            return false;
        }

        int required = getRequiredRateCount();
        if (ArraySize(fromRates) >= required && ArrayGetAsSeries(fromRates)) {
            return this.calculate(fromMarketContext, fromHandlePool, fromResult, pipSize, fromRates, 1);
        }

        MqlRates rates[];
        ArraySetAsSeries(rates, true);
        int copied = CopyRates(fromMarketContext.symbolName, fromMarketContext.timeFrame, 1, required - 1, rates);
        if (copied != required - 1) {
            return false;
        }

        return this.calculate(fromMarketContext, fromHandlePool, fromResult, pipSize, rates, 0);
    }

private:
    /**
     * 平均高安差を求める直近の確定足本数。
     */
    static int getRecentBars() { return 3; }

    /**
     * 直近の確定足より1本前を基準ATRの参照位置とする。
     */
    static int getReferenceShift() { return getRecentBars() + 1; }

    /**
     * この比率未満を低変動とする。
     */
    static double getCalmUpperRatio() { return 0.8; }

    /**
     * この比率以上を高変動とする。
     */
    static double getActiveLowerRatio() { return 1.2; }

    /**
     * shift 1〜3の平均高安差とshift 4のATRを比較する。
     * @param fromFirst 確定足の先頭位置。現在足を含む系列は1、確定足だけの系列は0。
     */
    bool calculate(MarketContext &fromMarketContext, AverageTrueRangeHandlePool *fromHandlePool,
            PriceMovementInfo &fromResult, const double pipSize, const MqlRates &rates[], const int fromFirst) {
        double averageRange = 0.0;
        if (!getAverageRange(rates, fromFirst, averageRange)) {
            return false;
        }

        int referenceShift = getReferenceShift();
        AverageTrueRange averageTrueRange(fromMarketContext, fromHandlePool);
        double referenceAtr = 0.0;
        if (!averageTrueRange.getAtrValue(
                fromMarketContext,
                referenceShift,
                referenceAtr)) {
            return false;
        }

        if (!MathIsValidNumber(referenceAtr)
                || referenceAtr == EMPTY_VALUE
                || referenceAtr <= 0.0) {
            return false;
        }

        // 取得中に新しい足へ移った場合は異なる時点の値を混ぜない。
        if (iTime(fromMarketContext.symbolName, fromMarketContext.timeFrame, 1)
                    != rates[fromFirst].time
                || iTime(fromMarketContext.symbolName, fromMarketContext.timeFrame, referenceShift)
                    != rates[fromFirst + getRecentBars()].time) {
            return false;
        }

        double activityRatio = averageRange / referenceAtr;
        if (!MathIsValidNumber(activityRatio)) {
            return false;
        }

        fromResult.averageRangePips = averageRange / pipSize;
        fromResult.referenceAtrPips = referenceAtr / pipSize;
        fromResult.activityRatio = activityRatio;
        fromResult.referenceBarTime = rates[fromFirst].time;
        fromResult.level = classify(activityRatio);
        applySpread(fromMarketContext, averageRange, fromResult);
        fromResult.isValid = true;

        return true;
    }

    /**
     * 高安値と時刻の順序を検証し、直近の確定足だけで平均高安差を求める。
     */
    static bool getAverageRange(const MqlRates &rates[], const int fromFirst, double &fromAverageRange) {
        int recentBars = getRecentBars();
        double totalRange = 0.0;
        for (int i = fromFirst; i < fromFirst + recentBars; i++) {
            if (!MathIsValidNumber(rates[i].high)
                    || !MathIsValidNumber(rates[i].low)
                    || rates[i].high == EMPTY_VALUE
                    || rates[i].low == EMPTY_VALUE
                    || rates[i].high < rates[i].low
                    || rates[i].time <= rates[i + 1].time
                    || rates[i + 1].time <= 0) {
                return false;
            }

            totalRange += rates[i].high - rates[i].low;
        }

        fromAverageRange = totalRange / recentBars;

        return MathIsValidNumber(fromAverageRange);
    }

    /**
     * 平均高安差と基準ATRの比率を分類する。
     */
    static PriceMovementLevel classify(const double fromRatio) {
        if (fromRatio < getCalmUpperRatio()) {
            return PRICE_MOVEMENT_CALM;
        }

        if (fromRatio >= getActiveLowerRatio()) {
            return PRICE_MOVEMENT_ACTIVE;
        }

        return PRICE_MOVEMENT_NORMAL;
    }

    /**
     * 有効な気配値がある場合だけスプレッド倍率を追加する。
     */
    static void applySpread(const MarketContext &fromMarketContext, const double fromAverageRange,
            PriceMovementInfo &fromResult) {
        MqlTick quote;
        if (SymbolInfoTick(fromMarketContext.symbolName, quote)
                && MathIsValidNumber(quote.ask)
                && MathIsValidNumber(quote.bid)
                && quote.ask != EMPTY_VALUE
                && quote.bid != EMPTY_VALUE
                && quote.bid > 0.0
                && quote.ask > quote.bid) {
            double rangeSpreadRatio = fromAverageRange / (quote.ask - quote.bid);
            if (MathIsValidNumber(rangeSpreadRatio)) {
                fromResult.rangeSpreadRatio = rangeSpreadRatio;
                fromResult.isSpreadValid = true;
            }
        }
    }
};

#endif // MSTNG_ANALYSIS_PRICE_MOVEMENT_ANALYZER_MQH
