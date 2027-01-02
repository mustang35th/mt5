//+------------------------------------------------------------------+
//|                              ExpertAdvisorMtf3In3M5Indicator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EXPERT_ADVISOR_MTF3_IN3_M5_INDICATOR_MQH
#define MSTNG_EXPERT_ADVISOR_MTF3_IN3_M5_INDICATOR_MQH

#include <Mstng\ExpertAdvisor\Entry\Mtf3In3IndicatorEntryFilter.mqh>
#include <Mstng\ExpertAdvisor\Strategy\ExpertAdvisorMtf3In3M5.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryPolicy.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotEntryRanks.mqh>

/**
 * 通常版M5では基底クラスのH1 EMA200に続いてH4を確認し、初回成立後にH1親波の値幅を確認する。
 * 第3波FEの上限・取得可否はENTRY条件に使用しない。
 * 採用したD1波動の上下方向が売買方向と一致することも要求する。
 * 分析値は変更せず、表示・保存には実測値を引き続き使用する。
 */
class ExpertAdvisorMtf3In3M5Indicator : public ExpertAdvisorMtf3In3M5 {
public:
    /**
     * D1を含む片足補正と通貨強弱の方向一致を使用して初期化する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     * @param fromIsDrawArrow シグナル矢印を描画する場合true。
     */
    ExpertAdvisorMtf3In3M5Indicator(
        MarketContext &fromMarketContext,
        bool fromIsDrawArrow = true
    ) : ExpertAdvisorMtf3In3M5(fromMarketContext, fromIsDrawArrow, false, true, 1) {
    }

protected:
    /**
     * 通常版M5とMonitorで両期間の有効順位を確認する。
     */
    virtual bool isCurrencyStrengthDataAvailable(const CurrencyStrengthExecutionInfo &fromExecutionInfo) override {
        return ZigZagElliotEntryRanks::hasExact(fromExecutionInfo, PERIOD_M5);
    }

    /**
     * M5の長中期・中短期の方向を確認する。
     */
    virtual bool isCurrencyStrengthDirectionConditionMatched(const CurrencyStrengthExecutionInfo &fromExecutionInfo) override {
        return ZigZagElliotEntryRanks::aligned(fromExecutionInfo, PERIOD_M5, this.isBuy);
    }

    /**
     * TodayRateで桁を揃えた判定時スプレッドに、通常版とMonitorの共通上限を適用する。
     */
    virtual bool isSpread() override {
        return ZigZagElliotEntryPolicy::acceptsSpread(PERIOD_M5, this.elliotAll.todayRate.spread);
    }
    /**
     * M15・M5の主波条件に加え、採用したD1波動方向が売買方向と一致するか確認する。
     * D1のBuySell補正は維持し、補正時は再分析したWaveを使用する。波番号・確定状態は制限しない。
     */
    virtual bool isTimeFrameWaveConditionMatched() override {
        if (!ExpertAdvisorMtf3In3M5::isTimeFrameWaveConditionMatched()
                || this.marketContext.timeFrame != PERIOD_M5) {
            return false;
        }

        return Mtf3In3IndicatorEntryFilter::matchesDailyWave(this.elliotAll, this.marketContext.symbolName, this.isBuy);
    }

    /**
     * H1・H4のEMA200方向をシグナル回数の加算前に確認する。
     */
    virtual Mtf3In3JudgeStep evaluateEma200JudgeStep() override {
        return Mtf3In3IndicatorEntryFilter::evaluateFrameEma200(PERIOD_M5,
            this.isTimeFrameEma200ConditionMatched(), this.getSourceElliotAll(), this.marketContext.symbolName, this.isBuy);
    }

    /**
     * 初回シグナル成立後、採用したH1親波の値幅でENTRYを判定する。
     */
    virtual bool isTimeFrameEntryConditionMatched(string &fromRejectReason) override {
        return Mtf3In3IndicatorEntryFilter::isFrameRangeAllowed(PERIOD_M5, this.elliotAll,
            this.isBuy, this.marketContext, this.entryH1Range, this.logger, fromRejectReason);
    }
};

#endif
