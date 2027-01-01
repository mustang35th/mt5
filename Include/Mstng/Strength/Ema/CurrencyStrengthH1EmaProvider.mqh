//+------------------------------------------------------------------+
//|                                CurrencyStrengthH1EmaProvider.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_CURRENCY_STRENGTH_H1_EMA_PROVIDER_MQH
#define MSTNG_CURRENCY_STRENGTH_H1_EMA_PROVIDER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Oscillator\Ema200.mqh>
#include <Mstng\Strength\CurrencyStrengthPairVote.mqh>
#include <Mstng\Strength\Ema\CurrencyStrengthEmaStore.mqh>
#include <Mstng\Strength\Entry\CurrencyStrengthEntryCandidate.mqh>
#include <Mstng\Util\WarmUpSeriesUtil.mqh>

/**
 * 取引銘柄と時間足ごとに、H1票と同時点のH4・H1確定足の共通EMA200判定を保持する。
 */
class CurrencyStrengthH1EmaProvider : public CurrencyStrengthEmaStore {
public:
    /**
     * H1は集計で使用した確定票、H4は対象M5を含む足の直前の確定足を使用する。
     * 新しいH4足が未生成の場合は前々足で代用しない。
     */
    bool update(
        CurrencyStrengthPairVote &fromPairVote,
        const datetime fromTargetM5BarTime,
        CurrencyStrengthEntryCandidate &fromCandidate
    ) {
        fromCandidate.resetH4Ema();
        fromCandidate.resetH1Ema();

        if (fromPairVote.timeFrame != PERIOD_H1
                || fromPairVote.canonicalSymbolName != fromCandidate.symbolName
                || fromPairVote.resolvedSymbolName == ""
                || fromPairVote.barTime <= 0
                || fromTargetM5BarTime <= 0
                || fromPairVote.barTime + PeriodSeconds(PERIOD_H1)
                    > fromTargetM5BarTime) {
            return false;
        }

        string symbolName = fromPairVote.resolvedSymbolName;
        datetime bars[2];
        int seconds = PeriodSeconds(PERIOD_H4);
        if (CopyTime(symbolName, PERIOD_H4, fromTargetM5BarTime, 2, bars) != 2
                || bars[0] <= 0 || bars[0] + seconds > bars[1]
                || bars[1] > fromTargetM5BarTime || bars[1] + seconds <= fromTargetM5BarTime) {
            return false;
        }

        return this.readClosed(symbolName, PERIOD_H4, bars[0], fromCandidate)
            && this.readClosed(symbolName, PERIOD_H1, fromPairVote.barTime, fromCandidate);
    }

private:
    /**
     * 同じ確定足で取得済みならハンドルの分析値を再利用する。
     * 更新失敗時は過去の判定を使用せず、次の更新で再試行する。
     */
    bool readClosed(const string fromSymbolName, const ENUM_TIMEFRAMES fromFrame,
            const datetime fromClosedTime, CurrencyStrengthEntryCandidate &fromResult) {
        int sourceShift = iBarShift(
            fromSymbolName,
            fromFrame,
            fromClosedTime,
            true
        );

        if (sourceShift < 0
                || iTime(fromSymbolName, fromFrame, sourceShift)
                    != fromClosedTime) {
            return false;
        }

        int profileCloseShift = ZigZagElliotAnalysisProfile::getEma200CloseShift();

        if (profileCloseShift < 1) {
            return false;
        }

        // 対象の確定足をshift 1相当とし、共通参照足と比較間隔を維持する。
        int closeShift = sourceShift + profileCloseShift - 1;
        datetime emaBarTime = iTime(fromSymbolName, fromFrame, closeShift);
        int compareOffset =
            ZigZagElliotAnalysisProfile::getEma200CompareBarIndex()
            - profileCloseShift;

        if (emaBarTime <= 0
                || emaBarTime > fromClosedTime
                || compareOffset <= 0) {
            return false;
        }

        MarketContext context(fromSymbolName, fromFrame);
        int maximumOffset = compareOffset;

        if (ZigZagElliotAnalysisProfile::getEma200CountBars() > maximumOffset) {
            maximumOffset = ZigZagElliotAnalysisProfile::getEma200CountBars();
        }

        int requiredBars = closeShift + maximumOffset
            + ZigZagElliotAnalysisProfile::getEma200Period();

        // 比較対象の最も古いEMAにも200本分の価格系列を確保する。
        if (Bars(fromSymbolName, fromFrame) < requiredBars
                || !WarmUpSeriesUtil::isSeriesSynchronized(context)) {
            ENUM_TIMEFRAMES timeFrames[] = {fromFrame};
            WarmUpSeriesUtil::warmUp(context, timeFrames, requiredBars);

            return false;
        }

        int index = this.getOrCreate(fromSymbolName, fromFrame);
        if (index < 0) {
            return false;
        }

        Ema200 *ema200 = this.ema200Values[index];
        if (this.cachedTimes[index] != emaBarTime) {
            this.cachedTimes[index] = 0;
            if (!ema200.update(context, closeShift + compareOffset,
                    ZigZagElliotAnalysisProfile::getEma200CountBars(),
                    ZigZagElliotAnalysisProfile::getEma200MinSlopePips(), closeShift)) {
                return false;
            }

            if (iTime(fromSymbolName, fromFrame, sourceShift) != fromClosedTime
                    || iTime(fromSymbolName, fromFrame, closeShift) != emaBarTime
                    || !MathIsValidNumber(ema200.ema200Shift1)
                    || ema200.ema200Shift1 == EMPTY_VALUE || ema200.ema200Shift1 <= 0) {
                return false;
            }

            this.cachedTimes[index] = emaBarTime;
        }

        if (fromFrame == PERIOD_H4) {
            fromResult.h4EmaAvailable = true;
            fromResult.h4EmaIsBuy = ema200.isBuy;
            fromResult.h4EmaIsSell = ema200.isSell;
            fromResult.h4EmaBarTime = emaBarTime;
            fromResult.h4EmaValue = ema200.ema200Shift1;
            fromResult.h4EmaDigits = context.digits;
            fromResult.h4EmaCloseDiffPips = ema200.closeEma200DiffPips;
            fromResult.h4EmaSlopePips = ema200.slopePips;
        } else {
            fromResult.h1EmaAvailable = true;
            fromResult.h1EmaIsBuy = ema200.isBuy;
            fromResult.h1EmaIsSell = ema200.isSell;
            fromResult.h1EmaBarTime = emaBarTime;
            fromResult.h1EmaValue = ema200.ema200Shift1;
            fromResult.h1EmaDigits = context.digits;
            fromResult.h1EmaCloseDiffPips = ema200.closeEma200DiffPips;
            fromResult.h1EmaSlopePips = ema200.slopePips;
        }

        return true;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_H1_EMA_PROVIDER_MQH
