//+------------------------------------------------------------------+
//|                          DrawCurrencyStrengthRankSignalLabel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_RANK_SIGNAL_LABEL_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_RANK_SIGNAL_LABEL_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Chart\ChartRedrawRequest.mqh>
#include <Mstng\Draw\Strength\Label\CurrencyStrengthRankLabel.mqh>

/**
 * 通貨強弱順位差による売買方向をサブパネル右上へ描画する。
 */
class DrawCurrencyStrengthRankSignalLabel {
public:
    /**
     * 描画対象チャートとオブジェクト識別子を指定して初期化する。
     *
     * @param fromChartId 描画対象チャートID。
     * @param fromObjectSuffix オブジェクト名を一意にする接尾辞。
     * @param fromRedrawRequest 再描画要求の集約先。NULLの場合は従来どおり再描画する。
     */
    DrawCurrencyStrengthRankSignalLabel(
        const long fromChartId,
        const string fromObjectSuffix,
        ChartRedrawRequest *fromRedrawRequest = NULL
    ) {
        this.label.initialize(fromChartId, Constant::PREFIX_FIXED + "CurrencyStrengthRankSignal_" + fromObjectSuffix,
            27, 12, fromRedrawRequest);
    }

    /**
     * デストラクタ。
     */
    ~DrawCurrencyStrengthRankSignalLabel() {
        this.clear();
    }

    /**
     * 指定サブウィンドウの右上へ売買方向を描画する。
     * 固定座標は初期化時に設定し、文字・色・説明は変更時だけ反映する。
     *
     * @param fromSubWindow 描画対象サブウィンドウ番号。
     * @param fromText 表示する売買方向。
     * @param fromColor 文字色。
     * @param fromTooltip マウスを重ねたときに表示する説明。
     * @return 描画に成功した場合true。
     */
    bool draw(
        const int fromSubWindow,
        const string fromText,
        const color fromColor,
        const string fromTooltip = ""
    ) {
        return this.label.draw(fromSubWindow, fromText, fromColor, false, true, fromTooltip);
    }

    /**
     * 売買方向ラベルを削除する。
     */
    void clear() {
        this.label.clear();
    }

private:
    /** 表示先と反映済みの内容を保持するラベル。 */
    CurrencyStrengthRankLabel label;
};

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_RANK_SIGNAL_LABEL_MQH
