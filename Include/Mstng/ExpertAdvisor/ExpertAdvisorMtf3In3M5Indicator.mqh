//+------------------------------------------------------------------+
//|                              ExpertAdvisorMtf3In3M5Indicator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_EXPERT_ADVISOR_MTF3_IN3_M5_INDICATOR_MQH
#define MSTNG_EXPERT_ADVISOR_MTF3_IN3_M5_INDICATOR_MQH

#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3M5.mqh>
#include <Mstng\ExpertAdvisor\Mtf3In3IndicatorEntryFilter.mqh>
#include <Mstng\Indicator\ZigZagElliot\ZigZagElliotEntryPolicy.mqh>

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
     * M15・M5の主波条件に加え、採用したD1波動方向が売買方向と一致するか確認する。
     * D1のBuySell補正は維持し、補正時は再分析したWaveを使用する。波番号・確定状態は制限しない。
     */
    virtual bool isTimeFrameWaveConditionMatched() override {
        if (!ExpertAdvisorMtf3In3M5::isTimeFrameWaveConditionMatched()
                || this.marketContext.timeFrame != PERIOD_M5 || this.elliotAll == NULL) {
            return false;
        }

        Elliot *d1 = this.elliotAll.getElliot(PERIOD_D1);
        if (d1 == NULL || d1.marketContext.timeFrame != PERIOD_D1
                || d1.marketContext.symbolName != this.marketContext.symbolName
                || d1.getLatestWave() == NULL || d1.getLatestPoint() == NULL) {
            return false;
        }

        return d1.getLatestWave().isUptrend == this.isBuy;
    }

    /**
     * H1・H4のEMA200方向をシグナル回数の加算前に確認する。
     */
    virtual Mtf3In3JudgeStep evaluateEma200JudgeStep() override {
        ZigZagElliotEntryPolicy policy;
        policy.loadM5();

        return Mtf3In3IndicatorEntryFilter::evaluateEma200(this.isTimeFrameEma200ConditionMatched(),
            policy.requireH4Ema200, this.getSourceElliotAll(), this.marketContext.symbolName, this.isBuy);
    }

    /**
     * 初回シグナル成立後、採用したH1親波の値幅でENTRYを判定する。
     */
    virtual bool isTimeFrameEntryConditionMatched(string &fromRejectReason) override {
        ZigZagElliotEntryPolicy policy;
        policy.loadM5();

        return Mtf3In3IndicatorEntryFilter::isH1RangeAllowed(this.elliotAll, this.isBuy,
            policy.limitH1Range, policy.rangeMode, this.marketContext,
            this.entryH1Range, this.logger, fromRejectReason);
    }
};

#endif
