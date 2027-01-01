//+------------------------------------------------------------------+
//|                          DrawCurrencyStrengthRankPeriodLabel.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2026, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_RANK_PERIOD_LABEL_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_RANK_PERIOD_LABEL_MQH

#include <Mstng\Constant\Constant.mqh>
#include <Mstng\Draw\Chart\ChartRedrawRequest.mqh>
#include <Mstng\Draw\Strength\Label\CurrencyStrengthRankLabel.mqh>

/**
 * 通貨強弱順位の選択期間をサブパネル右上へ描画する。
 */
class DrawCurrencyStrengthRankPeriodLabel {
public:
    /**
     * 描画対象チャートとオブジェクト識別子を指定して初期化する。
     *
     * @param fromChartId 描画対象チャートID。
     * @param fromObjectSuffix オブジェクト名を一意にする接尾辞。
     * @param fromRedrawRequest 再描画要求の集約先。NULLの場合は従来どおり再描画する。
     */
    DrawCurrencyStrengthRankPeriodLabel(
        const long fromChartId,
        const string fromObjectSuffix,
        ChartRedrawRequest *fromRedrawRequest = NULL
    ) {
        this.label.initialize(fromChartId, Constant::PREFIX_FIXED + "CurrencyStrengthRankPeriod_" + fromObjectSuffix,
            8, 10, fromRedrawRequest);
    }

    /**
     * デストラクタ。
     */
    ~DrawCurrencyStrengthRankPeriodLabel() {
        this.clear();
    }

    /**
     * 指定サブウィンドウの右上へ期間名を描画する。
     * ラベルが存在し、前回設定した表示先と文字列が同じ場合は設定と再描画を省く。
     * 固定座標と表示設定は初期化時に行い、更新時は文字・色だけを反映する。
     *
     * @param fromSubWindow 描画対象サブウィンドウ番号。
     * @param fromText 表示する期間名。
     * @return 描画または変更なしの確認に成功した場合true。
     */
    bool draw(const int fromSubWindow, const string fromText) {
        return this.label.draw(fromSubWindow, fromText, clrWhiteSmoke, true);
    }

    /**
     * 期間名ラベルを削除する。
     */
    void clear() {
        this.label.clear(false);
    }

private:
    /** 表示先と反映済みの内容を保持するラベル。 */
    CurrencyStrengthRankLabel label;
};

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_RANK_PERIOD_LABEL_MQH
