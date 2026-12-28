//+------------------------------------------------------------------+
//|                                         DrawSyncLogFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_SYNC_LOG_FORMATTER_MQH
#define MSTNG_DRAW_SYNC_LOG_FORMATTER_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Common\DrawSyncStatistics.mqh>

/**
 * 同期取得と画面変更の集計値を既存のDRAW_SYNC書式に整形する。
 */
class DrawSyncLogFormatter {
public:
    /**
     * 記録がある項目を定義順で出力する。集計結果は変更しない。
     */
    static string format(const DrawSyncStatistics &fromStats, const ulong fromNow) {
        ulong duration = 0;
        if (fromNow >= fromStats.started) {
            duration = (fromNow - fromStats.started) / 1000;
        }

        string names[syncMetricCount] = {"ObjectFind", "ObjectGetInteger", "ObjectGetString", "ChartGetInteger",
            "ChartGetDouble", "CopyRates", "iBarShift", "ChartTimePriceToXY", "ChartXYToTimePrice",
            "Other", "Panel", "Statistics", "ObservationStatus",
            "Wave", "Fit", "Alerts", "Axis", "ChangePrepare", "ChangeWave", "ChangeLayers"};
        string message = StringFormat("DRAW_SYNC windowMs=%I64u", duration);
        for (int i = 0; i < ArraySize(names); i++) {
            if (fromStats.samples[i].calls > 0) {
                message += StringFormat(" %s(count=%I64u totalUs=%I64u maxUs=%I64u)",
                    names[i], fromStats.samples[i].calls, fromStats.samples[i].totalUs, fromStats.samples[i].maxUs);
            }
        }

        if (fromStats.samples[syncChartInteger].peakProperty >= 0
                && DrawSyncPolicy::isSlow(fromStats.samples[syncChartInteger].maxUs)) {
            message += StringFormat(" IntegerPeak(property=%s trackedWrites=%I64u)",
                EnumToString((ENUM_CHART_PROPERTY_INTEGER)fromStats.samples[syncChartInteger].peakProperty),
                fromStats.samples[syncChartInteger].propertyWrites);
        }

        if (fromStats.samples[syncChartDouble].peakProperty >= 0
                && DrawSyncPolicy::isSlow(fromStats.samples[syncChartDouble].maxUs)) {
            message += StringFormat(" DoublePeak(property=%s trackedWrites=%I64u)",
                EnumToString((ENUM_CHART_PROPERTY_DOUBLE)fromStats.samples[syncChartDouble].peakProperty),
                fromStats.samples[syncChartDouble].propertyWrites);
        }

        if (fromStats.peakSyncUs > 0) {
            message += StringFormat(" SyncPeak(api=%s us=%I64u trackedWrites=%I64u)", names[fromStats.peakApi], fromStats.peakSyncUs, fromStats.peakWrites);
        }

        if (fromStats.cumulativeLimits > 0) {
            message += StringFormat(" DrawBudget(cumulativeLimits=%I64u)", fromStats.cumulativeLimits);
        }

        if (fromStats.frameChecks > 0) {
            message += StringFormat(" FrameMiss(waveHits=%I64u noFrame=%I64u layoutMiss=%I64u inputMiss=%I64u requestMiss=%I64u)",
                fromStats.waveReuse[waveReuseHit], fromStats.waveReuse[waveReuseMissing], fromStats.waveReuse[waveReuseLayout],
                fromStats.waveReuse[waveReuseInput], fromStats.waveReuse[waveReuseRequest]);
        }

        for (int i = syncOther; i < syncChangePrepare; i++) {
            if (fromStats.findCalls[i] > 0) {
                message += StringFormat(" Find%s(count=%I64u totalUs=%I64u)",
                    names[i], fromStats.findCalls[i], fromStats.findUs[i]);
            }
        }

        message += StringFormat(" ViewChange(unchangedViews=%I64u fitChanges=%I64u)",
            fromStats.unchangedViews, fromStats.fitChanges);
        message += StringFormat(" DrawReuse(frameChecks=%I64u frameHits=%I64u offscreenSkips=%I64u axisFinds=%I64u rangeHits=%I64u syncDefers=%I64u statusFinds=%I64u)",
            fromStats.frameChecks, fromStats.frameHits, fromStats.offscreenSkips,
            fromStats.axisFinds, fromStats.rangeHits, fromStats.syncDefers, fromStats.statusFinds);

        return message;
    }
};

#endif // MSTNG_DRAW_SYNC_LOG_FORMATTER_MQH
