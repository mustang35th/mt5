//+------------------------------------------------------------------+
//|                                           DrawMonitorSummary.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MONITOR_SUMMARY_MQH
#define MSTNG_DRAW_MONITOR_SUMMARY_MQH

#include <Mstng\Draw\Monitor\DrawMonitorObjectRegistry.mqh>
#include <Mstng\Draw\Monitor\MonitorTimeFormatter.mqh>
#include <Mstng\Draw\Monitor\ZigZagElliotMonitorLayout.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorProgress.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Selection\ZigZagElliotMonitorPriority.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>

/**
 * 一覧の空表示、今回の判定進捗、直近の処理状況と自動表示の選定理由を描画する。
 */
class DrawMonitorSummary {
public:
    /**
     * 対象足の判定件数と一覧に保持した前回分を含む件数を区別して表示する。
     */
    static void draw(DrawMonitorObjectRegistry &fromRegistry, const ZigZagElliotMonitorLayout &fromLayout,
            const string fromObjectPrefix, const int fromStateCount, const int fromConfirmedCount,
            const int fromEntryCount, const bool fromMonitoring, const int fromOpenCount,
            const int fromMaxOpenCharts, const datetime fromLastEvaluationTime,
            const ZigZagElliotMonitorProgress &fromProgress) {
        string emptyText = "";
        if (fromStateCount == 0) {
            emptyText = "監視対象がありません";
        } else if (fromLayout.visibleRowCount == 0) {
            emptyText = "一覧表示にはチャートの高さが必要です";
        }

        if (emptyText != "") {
            fromRegistry.drawLabel("Empty", fromLayout.contentLeft, fromLayout.rowsTop + 4, fromLayout.contentWidth,
                fromLayout.bodyFontSize, clrSilver, emptyText, emptyText);
        } else {
            // 空文字のラベルは既定文字が表示されるため、通常表示では削除する。
            fromRegistry.removeObject(fromObjectPrefix + "Empty");
        }

        string summary = "対象" + MonitorFrame::label() + " " + MonitorTimeFormatter::formatServerTime(fromProgress.targetBarTime)
            + StringFormat(" SRV  ・ 判定済み %d / %d  ・ ENTRY %d",
                fromProgress.completedCount, fromProgress.totalCount, fromProgress.entryCount);
        string progressCounts = StringFormat("待機 %d  ・ 未確認 %d  ・ エラー %d  ・ 確認中 %d",
            fromProgress.waitingCount, fromProgress.uncheckedCount,
            fromProgress.errorCount, fromProgress.checkingCount);
        string summaryTooltip = summary + "\n" + progressCounts
            + "\n判定済みは、この対象" + MonitorFrame::label() + "の成立・不成立が確定した通貨数です。"
            + StringFormat("\n起動・監視再開後の確認済み %d / %d", fromConfirmedCount, fromStateCount)
            + StringFormat("\n保持中のENTRY表示 %d（前回の対象足を含む）", fromEntryCount);
        if (fromLayout.visibleRowCount < fromStateCount) {
            summaryTooltip += StringFormat("\n一覧 %d / %d（高さ不足）", fromLayout.visibleRowCount, fromStateCount);
        }

        string activityText = "確認前";
        color activityColor = C'201,211,222';
        if (!fromMonitoring) {
            activityText = "監視停止";
            activityColor = clrSilver;
        } else if (fromProgress.activeSymbol != "") {
            activityText = "確認中 " + fromProgress.activeSymbol;
            activityColor = C'135,206,250';
        } else if (fromProgress.lastSymbol != "") {
            activityText = "直前 " + fromProgress.lastSymbol
                + "（" + MonitorTimeFormatter::formatDuration(fromProgress.lastDurationMs) + "）";
        }

        if (fromMonitoring) {
            if (fromProgress.totalCount == 0) {
                activityText += "  ・ 監視対象なし";
            } else if (fromProgress.checkingCount > 0 || fromProgress.uncheckedCount > 0) {
                activityText += "  ・ 順次確認中";
            } else if (fromProgress.waitingCount > 0 || fromProgress.errorCount > 0) {
                activityText += "  ・ データ再確認待ち";
            } else {
                activityText += "  ・ 次の" + MonitorFrame::label() + "足待ち";
            }
        }

        string activityTooltip = activityText + "\n" + progressCounts
            + "\n直前の確認通貨：" + fromProgress.lastSymbol
            + "\n直前の確認処理時間：" + MonitorTimeFormatter::formatDuration(fromProgress.lastDurationMs)
            + "\n処理時間にはチャート表示処理を含めません。";
        activityText += "  ・ " + progressCounts;
        string openCountText = IntegerToString(fromOpenCount);
        if (fromOpenCount < 0) {
            openCountText = "不明";
        }

        string cycleText = "最終確認 " + MonitorTimeFormatter::formatJapanTime(fromLastEvaluationTime)
            + StringFormat(" JST  ・ 表示 %s / %d枚", openCountText, fromMaxOpenCharts);
        string cycleTooltip = cycleText + "\n最終確認：" + MonitorTimeFormatter::formatServerTime(fromLastEvaluationTime)
            + " SRV\n最後に判定・データ確認を試みた時刻です。";
        if (fromOpenCount < 0) {
            cycleTooltip += "\n管理チャート枚数を参照できません。";
        }

        if (fromProgress.selectionMessage != "") {
            cycleTooltip = fromProgress.selectionMessage + "\n" + cycleTooltip
                + "\n" + ZigZagElliotMonitorPriority::getSelectionGuide();
            cycleText = fromProgress.selectionMessage;
        }

        fromRegistry.drawLabel("Summary", fromLayout.contentLeft, fromLayout.footerTop, fromLayout.contentWidth,
            fromLayout.bodyFontSize, C'201,211,222', summary, summaryTooltip);
        fromRegistry.drawLabel("Activity", fromLayout.contentLeft, fromLayout.footerTop + 24, fromLayout.contentWidth,
            fromLayout.bodyFontSize, activityColor, activityText, activityTooltip);
        fromRegistry.drawLabel("Cycle", fromLayout.contentLeft, fromLayout.footerTop + 48, fromLayout.contentWidth,
            fromLayout.bodyFontSize, C'153,167,184', cycleText, cycleTooltip);
    }
};

#endif // MSTNG_DRAW_MONITOR_SUMMARY_MQH
