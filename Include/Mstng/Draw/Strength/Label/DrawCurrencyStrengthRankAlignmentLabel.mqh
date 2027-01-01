//+------------------------------------------------------------------+
//|                       DrawCurrencyStrengthRankAlignmentLabel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_RANK_ALIGNMENT_LABEL_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_RANK_ALIGNMENT_LABEL_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Strength\Label\CurrencyStrengthRankLabel.mqh>

/**
 * 長中期と中短期の順位方向一致状態をサブパネル右上へ描画する。
 */
class DrawCurrencyStrengthRankAlignmentLabel {
public:
    /**
     * 描画対象チャートとオブジェクト識別子を指定して初期化する。
     *
     * @param fromChartId 描画対象チャートID。
     * @param fromObjectSuffix オブジェクト名を一意にする接尾辞。
     */
    DrawCurrencyStrengthRankAlignmentLabel(
        const long fromChartId,
        const string fromObjectSuffix
    ) {
        this.label.initialize(fromChartId, Constant::PREFIX_FIXED + "CurrencyStrengthRankAlignment_" + fromObjectSuffix,
            49, 10, NULL);
    }

    /**
     * デストラクタ。
     */
    ~DrawCurrencyStrengthRankAlignmentLabel() {
        this.clear();
    }

    /**
     * 指定サブウィンドウの右上へ方向一致状態を描画する。
     *
     * @param fromSubWindow 描画対象サブウィンドウ番号。
     * @param fromText 表示する方向一致状態。
     * @param fromColor 文字色。
     * @return 描画に成功した場合true。
     */
    bool draw(
        const int fromSubWindow,
        const string fromText,
        const color fromColor
    ) {
        return this.label.draw(fromSubWindow, fromText, fromColor);
    }

    /**
     * 方向一致状態ラベルを削除する。
     */
    void clear() {
        this.label.clear();
    }

private:
    /** 表示先と反映済みの内容を保持するラベル。 */
    CurrencyStrengthRankLabel label;
};

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_RANK_ALIGNMENT_LABEL_MQH
