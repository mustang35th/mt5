//+------------------------------------------------------------------+
//|                              ZigZagElliotLiveComparisonState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZZE_LIVE_COMPARISON_STATE_MQH
#define MSTNG_ZZE_LIVE_COMPARISON_STATE_MQH

#include <Mstng\Common\JpyPipConversion.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\ZigZagElliotJudgmentResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\ElliotCorrectionValidator.mqh>
#include <Mstng\Indicator\ZigZagElliot\Correction\ZigZagElliotLiveComparisonBuilder.mqh>

/**
 * 最新の判定で生成した比較パネルを保持する。採用分析のポインタは保持しない。
 */
struct ZigZagElliotLiveComparisonState {
    /** 補正記録へ複製せず渡す判定時点の比較。画面からの読出しは足の一致を検証する。 */
    ElliotPanelComparisonData panelComparison;

    /**
     * 次の判定に使う表示用換算を受け取る。警告・DB保存のレートとは独立する。
     */
    void setConversion(const JpyPipConversion &fromConversion) {
        this.panelConversion = fromConversion;
    }

    /**
     * 最新の分析結果で補正前後の比較を組み立てる。
     */
    void build(ElliotAll *fromOriginal, const ZigZagElliotJudgmentResult &fromJudgment,
            const ZigZagElliotConfig &fromConfig) {
        ZigZagElliotLiveComparisonBuilder::build(fromOriginal, fromJudgment,
            fromConfig, this.panelConversion, this.panelComparison);
    }

    /**
     * 同じ銘柄・時間足・対象足の比較値だけを現在パネルへコピーする。
     * 足内の最新分析とは時刻が異なり得るため、元・補正後の組を丸ごと返す。
     */
    void copyPanelComparison(ElliotAll *fromCurrent, ElliotPanelComparisonData &fromData) {
        fromData.clear();
        if (!ElliotCorrectionValidator::matchesBar(fromCurrent, this.panelComparison)) {
            return;
        }

        fromData = this.panelComparison;
    }

    /**
     * 分析失敗時や判定開始時には比較だけを破棄し、受け取った換算値を維持する。
     */
    void clear() {
        this.panelComparison.clear();
    }

    /**
     * 終了・再初期化では換算値も破棄する。
     */
    void reset() {
        this.clear();
        this.panelConversion.clear();
    }

private:
    /** 現在パネルと同じ判定時点のJPY換算。 */
    JpyPipConversion panelConversion;
};

#endif // MSTNG_ZZE_LIVE_COMPARISON_STATE_MQH
