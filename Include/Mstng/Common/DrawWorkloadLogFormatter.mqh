//+------------------------------------------------------------------+
//|                                     DrawWorkloadLogFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_WORKLOAD_LOG_FORMATTER_MQH
#define MSTNG_DRAW_WORKLOAD_LOG_FORMATTER_MQH

#include <Mstng\Common\DrawWorkloadCounters.mqh>

/**
 * 診断区間の集計値を既存のTIMINGログ形式に変換する。
 */
class DrawWorkloadLogFormatter {
public:
    /**
     * 集計値を変更せずログを組み立てる。
     */
    static string format(const DrawWorkloadCounters &fromTotals) {
        string result = StringFormat(" buildTime=%I64d Work(reads=%I64u sqlRows=%I64u sqlUs=%I64u versionChanges=%I64u symbolHits=%I64u",
            (long)__DATETIME__, fromTotals.reads, fromTotals.sqlRows, fromTotals.sqlUs, fromTotals.versionChanges, fromTotals.symbolHits);
        result += StringFormat(" inverseApi=%I64u inverseWindow=%I64u outside=%I64u markerSeries=%I64u markerShape=%I64u markerShift=%I64u markerAdvance=%I64u",
            fromTotals.apiFailures, fromTotals.otherWindows, fromTotals.outside, fromTotals.markerSeries, fromTotals.markerShape,
            fromTotals.markerShift, fromTotals.markerAdvance);
        for (int i = 0; i < workloadGroupCount; i++) {
            if (fromTotals.calls[i] > 0) {
                string name = DrawWorkloadGroup::logName(i);
                result += StringFormat(" %sCalls=%I64u %sUs=%I64u", name, fromTotals.calls[i], name, fromTotals.waitUs[i]);
                if (fromTotals.findPeakUs[i] > 0) {
                    result += StringFormat(" %sMaxUs=%I64u", name, fromTotals.findPeakUs[i]);
                }
            }
        }

        result += StringFormat(" panelDraw=%I64u panelSkip=%I64u panelBuildUs=%I64u buttonWrites=%I64u",
            fromTotals.panelDraw, fromTotals.panelSkip, fromTotals.panelBuildUs, fromTotals.buttonWrites);
        result += StringFormat(" markerViewReuse=%I64u markerCopySkip=%I64u auditDeferred=%I64u",
            fromTotals.markerViewReuse, fromTotals.markerCopySkip, fromTotals.auditDeferred);

        result += StringFormat(" panelFront=%I64u panelDeleted=%I64u panelFail=%I64u viewSame=%I64u viewMoved=%I64u",
            fromTotals.panelFront, fromTotals.panelDeleted, fromTotals.panelFail, fromTotals.viewSame, fromTotals.viewMoved);

        result += StringFormat(" markerFindSkip=%I64u markerProjectionSkip=%I64u panelFrontSkip=%I64u panelReplace=%I64u",
            fromTotals.markerFindSkip, fromTotals.markerProjectionSkip, fromTotals.panelFrontSkip, fromTotals.panelReplace);
        result += StringFormat(" markerRestoreSkip=%I64u timerLabelSkip=%I64u waveTimeSkip=%I64u",
            fromTotals.markerRestoreSkip, fromTotals.timerLabelSkip, fromTotals.waveTimeSkip);

        for (int i = 0; i < drawCheckDetailCount; i++) {
            if (fromTotals.checkDetails[i] > 0) {
                result += StringFormat(" %s=%I64u", EnumToString((ENUM_DRAW_CHECK_DETAIL)i), fromTotals.checkDetails[i]);
            }
        }

        if (fromTotals.idleMaxBars > 0) {
            result += StringFormat(" idleMaxBars=%I64d idleMaxBytes=%I64d", fromTotals.idleMaxBars, fromTotals.idleMaxBytes);
            for (int i = fromTotals.idleFrameCount - 1; i >= 0; i--) {
                string frame = StringSubstr(EnumToString(fromTotals.idleFrames[i]), 7);
                result += StringFormat(" idle%sBars=%d", frame, fromTotals.idleLengths[i]);
            }
        }

        result += formatFrontRequests(fromTotals) + ")" + fromTotals.invalidRange;
        if (fromTotals.viewErrorDetail >= viewApiFirstBar && fromTotals.viewErrorDetail <= viewApiPriceMax) {
            result += StringFormat(" ViewError(field=%s code=%d)", EnumToString(fromTotals.viewErrorDetail), fromTotals.viewError);
        }

        return result;
    }

private:
    /**
     * 原因のない項目は省き、既存の診断ログにだけ追記する。
     */
    static string formatFrontRequests(const DrawWorkloadCounters &fromTotals) {
        string text = "";
        for (int i = 0; i < frontReasonCount; i++) {
            if (fromTotals.frontRequests[i] > 0) {
                text += StringFormat(" %s=%I64u", EnumToString((ENUM_DRAW_FRONT_REASON)i), fromTotals.frontRequests[i]);
            }
        }

        return text;
    }
};

#endif // MSTNG_DRAW_WORKLOAD_LOG_FORMATTER_MQH
