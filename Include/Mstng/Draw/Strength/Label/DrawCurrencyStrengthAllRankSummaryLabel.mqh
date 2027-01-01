//+------------------------------------------------------------------+
//|                      DrawCurrencyStrengthAllRankSummaryLabel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_ALL_RANK_SUMMARY_LABEL_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_ALL_RANK_SUMMARY_LABEL_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Chart\ChartRedrawRequest.mqh>
#include <Mstng\Draw\Strength\Label\CurrencyStrengthRankLabel.mqh>

/**
 * 全通貨の最新順位サマリーをサブパネル右上へ描画する。
 */
class DrawCurrencyStrengthAllRankSummaryLabel {
public:
    /**
     * 描画対象チャートとオブジェクト識別子を指定して初期化する。
     *
     * @param fromChartId 描画対象チャートID。
     * @param fromObjectSuffix オブジェクト名を一意にする接尾辞。
     * @param fromRedrawRequest 再描画要求の集約先。NULLの場合は従来どおり再描画する。
     */
    DrawCurrencyStrengthAllRankSummaryLabel(
        const long fromChartId,
        const string fromObjectSuffix,
        ChartRedrawRequest *fromRedrawRequest = NULL
    ) {
        this.label.initialize(fromChartId, Constant::PREFIX_FIXED + "CurrencyStrengthAllRankSummary_" + fromObjectSuffix,
            38, 10, fromRedrawRequest);
    }

    /**
     * デストラクタ。
     */
    ~DrawCurrencyStrengthAllRankSummaryLabel() {
        this.clear();
    }

    /**
     * 指定サブウィンドウの右上へ全通貨の最新順位サマリーを描画する。
     * 固定設定は初期化時だけ反映し、文字・色は変更された項目だけ更新する。
     *
     * @param fromSubWindow 描画対象サブウィンドウ番号。
     * @param fromText 表示するサマリー。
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
     * 全通貨の最新順位サマリーを削除する。
     */
    void clear() {
        this.label.clear();
    }

private:
    /** 表示先と反映済みの内容を保持するラベル。 */
    CurrencyStrengthRankLabel label;
};

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_ALL_RANK_SUMMARY_LABEL_MQH
