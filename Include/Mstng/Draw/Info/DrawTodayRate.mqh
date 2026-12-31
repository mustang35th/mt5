//+------------------------------------------------------------------+
//|                                                DrawTodayRate.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_TODAY_RATE_MQH
#define MSTNG_DRAW_TODAY_RATE_MQH

#include <Mstng\Draw\Info\DrawInfoLabels.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Util\TodayRate.mqh>

/**
 * 当日高安・値幅と時間足を描画し、円換算値幅の表示有無を切り替える。
 */
class DrawTodayRate {
public:
    /**
     * 次回描画時に円換算ラベルの有無を確認する。
     */
    void reset() {
        this.diffJpyLabelCleared = false;
    }

    /**
     * 分析時に確定した表示文字を利用し、当日レートの再取得を避ける。
     */
    void draw(DrawInfoLabels &fromLabels, const string fromTimeFrameLabel, const TodayRate &fromRate) {
        fromLabels.update(infoTimeFrame, "TodayRateTimeFrame", clrWhite,
            DrawZigZagElliotInfoLayout::getHeaderFontSize(), fromTimeFrameLabel,
            DrawZigZagElliotInfoLayout::getWidth(), 0, "", ANCHOR_RIGHT_UPPER);

        const int fontSize = 20;

        fromLabels.update(infoHighTitle, "HighTitle", clrLightSkyBlue, fontSize, "H:", 0, 46);
        fromLabels.update(infoHigh, "High", clrLightSkyBlue, fontSize, fromRate.highLabel,
            DrawZigZagElliotInfoLayout::getPriceValueRightOffset(), 46, "", ANCHOR_RIGHT_UPPER);

        fromLabels.update(infoLowTitle, "LowTitle", clrLightPink, fontSize, "L:", 0, 76);
        fromLabels.update(infoLow, "Low", clrLightPink, fontSize, fromRate.lowLabel,
            DrawZigZagElliotInfoLayout::getPriceValueRightOffset(), 76, "", ANCHOR_RIGHT_UPPER);

        fromLabels.update(infoDiffTitle, "DiffTitle", clrKhaki, fontSize, "D:",
            DrawZigZagElliotInfoLayout::getSecondaryTitleLeftOffset(), 46);
        fromLabels.update(infoDiff, "Diff", clrKhaki, fontSize, fromRate.diffLabel,
            DrawZigZagElliotInfoLayout::getSecondaryValueLeftOffset(), 46);

        if (fromRate.diffJpy > 0) {
            this.diffJpyLabelCleared = false;

            fromLabels.update(infoDiffJpyTitle, "DiffJpyTitle", clrWhite, 15, "D Jpy:",
                DrawZigZagElliotInfoLayout::getSecondaryTitleLeftOffset(), 76);
            fromLabels.update(infoDiffJpy, "DiffJpy", clrWhite, 15, fromRate.diffJpyLabel,
                DrawZigZagElliotInfoLayout::getJpyValueLeftOffset(), 76);
        } else if (!this.diffJpyLabelCleared) {
            bool valueCleared = fromLabels.remove(infoDiffJpy, "DiffJpy");
            bool titleCleared = fromLabels.remove(infoDiffJpyTitle, "DiffJpyTitle");

            this.diffJpyLabelCleared = valueCleared && titleCleared;
        }
    }

private:
    /** 非表示の円換算値幅ラベルが存在しない、または削除要求が成功した場合true。 */
    bool diffJpyLabelCleared;
};

#endif // MSTNG_DRAW_TODAY_RATE_MQH
