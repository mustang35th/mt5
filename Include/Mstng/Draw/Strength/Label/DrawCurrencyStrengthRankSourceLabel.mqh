//+------------------------------------------------------------------+
//|                          DrawCurrencyStrengthRankSourceLabel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_RANK_SOURCE_LABEL_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_RANK_SOURCE_LABEL_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Chart\ChartRedrawRequest.mqh>
#include <Mstng\Draw\Strength\Label\CurrencyStrengthRankLabel.mqh>
#include <Mstng\Strength\CurrencyStrengthCalculationProfile.mqh>

/**
 * 最新通貨強弱順位の取得元をサブパネル右上へ描画する。
 */
class DrawCurrencyStrengthRankSourceLabel {
public:
    /**
     * 取得元に対応する基本表示を返す。時刻とエラーの表示は各画面で加える。
     */
    static void resolveSource(const string fromSourceMode, string &fromText, color &fromColor) {
        fromText = "SOURCE: -";
        fromColor = clrDimGray;
        string liveSourceMode =
            CurrencyStrengthCalculationProfile::getSourceMode(false);
        string testerSourceMode =
            CurrencyStrengthCalculationProfile::getSourceMode(true);

        if (fromSourceMode == liveSourceMode) {
            fromText = "SOURCE: LIVE";
            fromColor = clrLime;
        } else if (fromSourceMode == testerSourceMode) {
            fromText = "SOURCE: TESTER";
            fromColor = clrSilver;
        }
    }

    /**
     * 描画対象チャートとオブジェクト識別子を指定して初期化する。
     *
     * @param fromChartId 描画対象チャートID。
     * @param fromObjectSuffix オブジェクト名を一意にする接尾辞。
     * @param fromRedrawRequest 再描画要求の集約先。NULLの場合は従来どおり再描画する。
     */
    DrawCurrencyStrengthRankSourceLabel(
        const long fromChartId,
        const string fromObjectSuffix,
        ChartRedrawRequest *fromRedrawRequest = NULL
    ) {
        this.label.initialize(fromChartId, Constant::PREFIX_FIXED + "CurrencyStrengthRankSource_" + fromObjectSuffix,
            68, 10, fromRedrawRequest);
    }

    /**
     * デストラクタ。
     */
    ~DrawCurrencyStrengthRankSourceLabel() {
        this.clear();
    }

    /**
     * 指定サブウィンドウの右上へ最新順位の取得元を描画する。
     * 固定座標は初期化時に設定し、文字・色・説明は成功値から変わった項目だけ反映する。
     *
     * @param fromSubWindow 描画対象サブウィンドウ番号。
     * @param fromText 表示する取得元。
     * @param fromColor 文字色。
     * @param fromTooltip 取得状態の説明。空文字の場合は既定ツールチップを非表示にする。
     * @return 描画に成功した場合true。
     */
    bool draw(
        const int fromSubWindow,
        const string fromText,
        const color fromColor,
        const string fromTooltip = ""
    ) {
        string tooltip = fromTooltip;
        if (tooltip == "") {
            tooltip = "\n";
        }

        return this.label.draw(fromSubWindow, fromText, fromColor, false, true, tooltip);
    }

    /**
     * 最新順位取得元ラベルを削除する。
     */
    void clear() {
        this.label.clear();
    }

private:
    /** 表示先と反映済みの内容を保持するラベル。 */
    CurrencyStrengthRankLabel label;
};

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_RANK_SOURCE_LABEL_MQH
