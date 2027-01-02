//+------------------------------------------------------------------+
//|                                                DrawChartInfo.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_INFO_MQH
#define MSTNG_DRAW_CHART_INFO_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Draw\Info\DrawInfoLabels.mqh>
#include <Mstng\Draw\Info\DrawSymbolName.mqh>
#include <Mstng\Draw\Info\DrawTodayRate.mqh>
#include <Mstng\Draw\Info\DrawTradeTime.mqh>
#include <Mstng\Elliot\TradeTimeInfo.mqh>
#include <Mstng\Util\TodayRate.mqh>

/**
 * チャート右上の固定情報欄を管理し、分析後の描画と待機中の診断更新を分ける。
 */
class DrawChartInfo {
public:
    /**
     * チャート上のオブジェクトを削除せずに表示状態を初期化する。
     */
    DrawChartInfo() {
        this.resetDisplayState();
    }

    /**
     * 情報欄のフォントと右余白を設定する。
     */
    void configure(const int fromRightDistance, const string &fromFontFace) {
        this.symbolDraw.reset();
        this.infoLabels.configure(fromRightDistance, fromFontFace);
    }

    /**
     * 通貨名の左に判定時の補正状態を表示する。通常時は初回と解除時だけ削除する。
     */
    void drawCorrection(const string fromStatus) {
        if (fromStatus != "") {
            this.correctionCleared = false;
            this.infoLabels.update(infoCorrection, "Correction", clrOrange, 12, fromStatus,
                -10, 10, "矢印は判定時の売買方向の変化です。補正の成立はエントリー成立を意味しません。", ANCHOR_RIGHT_UPPER);
        } else if (!this.correctionCleared) {
            this.correctionCleared = this.infoLabels.remove(infoCorrection, "Correction");
        }
    }

    /**
     * 銘柄名と時間足、当日高安、値幅を順に描画する。
     */
    void drawTodayRate(const MarketContext &fromMarketContext, const TodayRate &fromRate) {
        this.infoLabels.beginLabelChecks(false);
        string fontFace = this.infoLabels.getFontFace();
        this.symbolDraw.draw(this.infoLabels, fromMarketContext.symbolName, fontFace);
        this.todayDraw.draw(this.infoLabels, fromMarketContext.timeFrameLabel, fromRate);
        this.infoLabels.endLabelChecks();
    }

    /**
     * 今回の分析時刻と実行時間を反映する。
     */
    void drawTime(const TradeTimeInfo &fromTime, const uint fromExecTime, const int fromIntervalSeconds) {
        this.infoLabels.beginLabelChecks(true);
        this.timeDraw.draw(this.infoLabels, fromTime, fromExecTime, fromIntervalSeconds);
        this.infoLabels.endLabelChecks();
    }

    /**
     * 分析結果がない待機中も実行時間ラベルだけを更新する。
     */
    void updateTimingStatus(UpdateTimingStats &fromStats, const int fromIntervalSeconds, const ulong fromCurrentTick) {
        this.timeDraw.updateTimingStatus(this.infoLabels, fromStats, fromIntervalSeconds, fromCurrentTick);
    }

    /**
     * 削除された情報欄のラベルだけ再確認する。
     */
    void noticeDeletion(const string fromName) {
        this.infoLabels.noticeDeletion(fromName);
    }

    /**
     * 固定情報欄のラベルを削除し、次回の描画に備える。
     */
    void clear() {
        this.infoLabels.clear();
        this.resetDisplayState();
    }

private:
    /** 補正状態の消去が完了しているか。 */
    bool correctionCleared;

    /** 右上情報欄の差分描画。 */
    DrawInfoLabels infoLabels;

    /** 当日高安・値幅と時間足の表示。 */
    DrawTodayRate todayDraw;

    /** 銘柄名の色分けと表示位置。 */
    DrawSymbolName symbolDraw;

    /** 時計・実行時間の表示。 */
    DrawTradeTime timeDraw;

    /**
     * 銘柄・当日レート・時計の表示履歴をまとめて破棄する。
     */
    void resetDisplayState() {
        this.correctionCleared = false;
        this.symbolDraw.reset();
        this.todayDraw.reset();
        this.timeDraw.reset();
    }
};

#endif // MSTNG_DRAW_CHART_INFO_MQH
