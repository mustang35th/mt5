#ifndef MSTNG_EXPERT_ADVISOR_MTF3_IN3_M5_INDICATOR_MQH
#define MSTNG_EXPERT_ADVISOR_MTF3_IN3_M5_INDICATOR_MQH

#include <Mstng\ExpertAdvisor\ExpertAdvisorMtf3In3M5.mqh>

/**
 * 通常版ZigZagElliotのM5でH1 EMA200方向一致を要求し、第3波FEは条件外にする。
 * EMA200方向は基底クラスのH1限定判定を使用する。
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
     * 第3波FEの上限・取得可否をENTRY条件に使用しない。
     * 波動・方向・GMMA等の共通条件は基底クラスで判定する。
     *
     * @param fromRejectReason 条件外のため空文字列を設定する。
     * @return 常にtrue。
     */
    virtual bool isTimeFrameEntryConditionMatched(string &fromRejectReason) override {
        fromRejectReason = "";

        return true;
    }
};

#endif
