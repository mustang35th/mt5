//+------------------------------------------------------------------+
//|                                        PriceMovementAnalyzer.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ANALYSIS_PRICE_MOVEMENT_ANALYZER_MQH
#define MSTNG_ANALYSIS_PRICE_MOVEMENT_ANALYZER_MQH

#include <Mstng\Common\MarketContext.mqh>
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
            + "|priceMovementRecentBars=3|priceMovementAtrPeriod=14"
            + "|priceMovementReferenceShift=4"
            + "|priceMovementCalmUpperRatio=0.8|priceMovementActiveLowerRatio=1.2";
    }

    /**
     * 現在足と値動き判定用の確定足を一括取得する本数を返す。
     */
    static int getRequiredRateCount() {
        // 現在足1本、直近の確定足3本、基準ATRの確定足1本。
        return 5;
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
     * shift 1〜3の平均高安差とshift 4のATRを比較する。
     * @param fromFirst 確定足の先頭位置。現在足を含む系列は1、確定足だけの系列は0。
     */
    bool calculate(MarketContext &fromMarketContext, AverageTrueRangeHandlePool *fromHandlePool,
            PriceMovementInfo &fromResult, const double pipSize, const MqlRates &rates[], const int fromFirst) {
        int referenceShift = getRequiredRateCount() - 1;
        int recentBars = referenceShift - 1;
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
                    != rates[fromFirst + recentBars].time) {
            return false;
        }

        double averageRange = totalRange / recentBars;
        double activityRatio = averageRange / referenceAtr;
        if (!MathIsValidNumber(averageRange) || !MathIsValidNumber(activityRatio)) {
            return false;
        }

        fromResult.averageRangePips = averageRange / pipSize;
        fromResult.referenceAtrPips = referenceAtr / pipSize;
        fromResult.activityRatio = activityRatio;
        fromResult.referenceBarTime = rates[fromFirst].time;
        fromResult.level = PRICE_MOVEMENT_NORMAL;
        if (activityRatio < 0.8) {
            fromResult.level = PRICE_MOVEMENT_CALM;
        } else if (activityRatio >= 1.2) {
            fromResult.level = PRICE_MOVEMENT_ACTIVE;
        }

        // スプレッドが取得できない場合も値幅とATRの比較は表示できる。
        MqlTick quote;
        if (SymbolInfoTick(fromMarketContext.symbolName, quote)
                && MathIsValidNumber(quote.ask)
                && MathIsValidNumber(quote.bid)
                && quote.ask != EMPTY_VALUE
                && quote.bid != EMPTY_VALUE
                && quote.bid > 0.0
                && quote.ask > quote.bid) {
            double rangeSpreadRatio = averageRange / (quote.ask - quote.bid);
            if (MathIsValidNumber(rangeSpreadRatio)) {
                fromResult.rangeSpreadRatio = rangeSpreadRatio;
                fromResult.isSpreadValid = true;
            }
        }

        fromResult.isValid = true;

        return true;
    }
};

#endif // MSTNG_ANALYSIS_PRICE_MOVEMENT_ANALYZER_MQH
