//+------------------------------------------------------------------+
//|                                                DrawTradeTime.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_TRADE_TIME_MQH
#define MSTNG_DRAW_TRADE_TIME_MQH

#include <Mstng\Common\UpdateTimingStats.mqh>
#include <Mstng\Draw\Info\DrawInfoLabels.mqh>
#include <Mstng\Draw\Info\DrawUpdateTiming.mqh>
#include <Mstng\Draw\Info\DrawZigZagElliotInfoLayout.mqh>
#include <Mstng\Elliot\TradeTimeInfo.mqh>
#include <Mstng\Util\TimeUtil.mqh>

/**
 * 分析時点の時計と、タイマー更新される実行時間ラベルを描画する。
 */
class DrawTradeTime {
public:
    /**
     * 次の分析に備えて実行時間と診断の保持値を初期化する。
     */
    void reset() {
        this.timingDraw.reset();
    }

    /**
     * 分析開始時の気配時刻（JST/サーバー）とJST基準の時差、実行時間を描画する。
     */
    void draw(DrawInfoLabels &fromLabels, const TradeTimeInfo &fromTime,
            const uint fromExecTime, const int fromIntervalSeconds) {
        color fontColor = clrWhite;
        string objectName = "Sysdate";
        int fontSize = DrawZigZagElliotInfoLayout::getTimeFontSize();

        string text = TimeUtil::formatYyyymmddhhmiss(fromTime.jstTime);
        string title = "JST";
        if (!DrawZigZagElliotInfoLayout::isCompact()) {
            title = "分析";
            text += " JST";
        }

        int jstTop = DrawZigZagElliotInfoLayout::getJstTop();
        int serverTop = DrawZigZagElliotInfoLayout::getServerTop();
        string tooltip = "分析開始時に取得した最終気配の時刻をJSTへ換算しています。";

        fromLabels.update(infoJstTitle, "JstTitle", fontColor, fontSize - 1, title, 0, jstTop, tooltip);
        fromLabels.update(infoJst, objectName + "JST", fontColor, fontSize, text,
            DrawZigZagElliotInfoLayout::getTimeValueLeftOffset(), jstTop, tooltip);

        int serverOffsetHour = -fromTime.jstOffsetHour;
        text = TimeUtil::formatYyyymmddhhmiss(fromTime.serverTime);
        tooltip = StringFormat("同じ分析開始時の最終気配時刻。サーバー時刻 = JST %+d時間", serverOffsetHour);

        fromLabels.update(infoServerTitle, "ServerTitle", fontColor, fontSize, "SRV", 0, serverTop, tooltip);
        fromLabels.update(infoServer, objectName + "GMT", fontColor, fontSize, text,
            DrawZigZagElliotInfoLayout::getTimeValueLeftOffset(), serverTop, tooltip);

        if (DrawZigZagElliotInfoLayout::isCompact()) {
            fromLabels.update(infoServerOffset, "ServerOffset", fontColor, fontSize - 2,
                StringFormat("分析時刻    SRV = JST %+dh", serverOffsetHour), 0, 174, tooltip);
        } else {
            fromLabels.update(infoServerOffset, "ServerOffset", fontColor, fontSize - 2,
                StringFormat("(%+dh)", serverOffsetHour), DrawZigZagElliotInfoLayout::getWidth(), serverTop + 2,
                tooltip, ANCHOR_RIGHT_UPPER);
        }

        this.timingDraw.capture(fromExecTime);
        this.timingDraw.draw(fromLabels, fromIntervalSeconds);
    }

    /**
     * 分析結果には触れずに更新診断だけを反映する。
     */
    void updateTimingStatus(DrawInfoLabels &fromLabels, UpdateTimingStats &fromStats,
            const int fromIntervalSeconds, const ulong fromCurrentTick) {
        this.timingDraw.update(fromLabels, fromStats, fromIntervalSeconds, fromCurrentTick);
    }

private:
    /** 前回実行時間と更新診断の表示状態。 */
    DrawUpdateTiming timingDraw;
};

#endif // MSTNG_DRAW_TRADE_TIME_MQH
