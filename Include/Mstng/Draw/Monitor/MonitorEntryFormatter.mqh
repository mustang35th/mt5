//+------------------------------------------------------------------+
//|                                        MonitorEntryFormatter.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MONITOR_ENTRY_FORMATTER_MQH
#define MSTNG_MONITOR_ENTRY_FORMATTER_MQH

#include <Mstng\Draw\Monitor\MonitorTimeFormatter.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorProgress.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorSymbolState.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>

/**
 * エントリーの方向、判定内訳と通貨行の説明を組み立てる。
 */
class MonitorEntryFormatter {
public:
    /**
     * 判定内訳の方向セルに、採用方向と各時間足の元方向を表示する。
     */
    static string getDetailDirectionTooltip(const ZigZagElliotMonitorDirectionSnapshot &fromDirections,
            const string fromDirectionText) {
        string tooltip = "採用した方向：" + fromDirectionText;
        if (!fromDirections.analyzed) {
            return tooltip + "\n元方向：未分析";
        }

        for (int i = 0; i < MonitorFrame::directionCount(); i++) {
            string periodText = EnumToString(fromDirections.items[i].timeFrame);
            StringReplace(periodText, "PERIOD_", "");
            string text = "—";
            if (fromDirections.items[i].available) {
                text = "SELL";
                if (fromDirections.items[i].isBuy) {
                    text = "BUY";
                }
            }

            tooltip += "\n" + periodText + " 元方向：" + text;
        }

        return tooltip;
    }

    /**
     * 元分析の売買方向と、採用された方向補正を時刻・判定理由とともに説明する。
     */
    static string getDirectionTooltip(ZigZagElliotMonitorSymbolState *fromState,
            const ZigZagElliotMonitorDirectionInfo &fromDirection,
            const ENUM_TIMEFRAMES fromTimeFrame, const bool fromActive,
            const datetime fromCurrentBarTime) {
        string timeFrameText = EnumToString(fromTimeFrame);
        StringReplace(timeFrameText, "PERIOD_", "");
        string text = fromState.canonicalSymbolName + " / " + timeFrameText + "方向"
            + "\n一覧は補正前の元分析の売買方向を表示しています。";
        bool available = fromState.result.directions.analyzed && fromDirection.available
            && fromDirection.timeFrame == fromTimeFrame;
        if (available) {
            string originalDirection = "SELL";
            if (fromDirection.isBuy) {
                originalDirection = "BUY";
            }

            text += "\n元方向：" + originalDirection;
            if (fromDirection.adoptedAvailable) {
                string adoptedDirection = "SELL";
                if (fromDirection.adoptedIsBuy) {
                    adoptedDirection = "BUY";
                }

                text += "\n採用方向：" + adoptedDirection;
                if (fromDirection.corrected && fromDirection.isBuy != fromDirection.adoptedIsBuy) {
                    text += "\n補：" + originalDirection + " → " + adoptedDirection
                        + " の方向補正が採用されています。表示色は元方向のままです。";
                }
            } else {
                text += "\n採用方向：—（有効な情報なし）";
            }
        } else if (fromState.result.directions.analyzed) {
            text += "\n元方向：—（未取得）";
        } else {
            text += "\n元方向：—（未分析）";
        }

        string reason = fromState.result.message;
        if (reason == "") {
            reason = fromState.result.shortMessage;
        }

        text += "\n分析対象" + MonitorFrame::label() + "：" + MonitorTimeFormatter::formatServerTime(fromState.result.directions.targetBarTime)
            + " SRV / " + MonitorTimeFormatter::formatJapanTime(fromState.result.directions.targetBarTime) + " JST"
            + "\n確認時刻：" + MonitorTimeFormatter::formatServerTime(fromState.result.evaluatedAtSrv)
            + " SRV / " + MonitorTimeFormatter::formatJapanTime(fromState.result.evaluatedAtSrv) + " JST"
            + "\n判定理由：" + reason;
        if (fromState.result.directions.targetBarTime > 0
                && fromState.result.directions.targetBarTime != fromCurrentBarTime) {
            text += "\n前回の" + MonitorFrame::label() + "の保存値です。現在の対象" + MonitorFrame::label() + "："
                + MonitorTimeFormatter::formatServerTime(fromCurrentBarTime) + " SRV";
        }

        if (fromActive) {
            text += "\n現在確認中です。表示は保存済みの元分析で、今回の確認はまだ完了していません。";
        }

        return text;
    }

    /**
     * 省略された説明と、サーバー時刻の判定根拠をツールチップへまとめる。
     */
    static string buildTooltip(ZigZagElliotMonitorSymbolState *fromState,
            const ZigZagElliotMonitorProgress &fromProgress, const bool fromDetailView) {
        string text = fromState.canonicalSymbolName + " / " + fromState.symbolName;
        if (fromDetailView) {
            if (fromState.result.details.reason != "") {
                text += "\n判定内訳：" + fromState.result.details.reason;
            }

            if (fromState.result.details.signalCount > 0) {
                text += "\n同一シグナルの確認回数：" + IntegerToString(fromState.result.details.signalCount);
            }
        }

        text += "\n現在の対象" + MonitorFrame::label() + "：" + MonitorTimeFormatter::formatServerTime(fromProgress.targetBarTime) + " SRV"
            + "\n直近の確認対象" + MonitorFrame::label() + "：" + MonitorTimeFormatter::formatServerTime(fromState.lastAttemptBarTime) + " SRV"
            + "\n判定：" + fromState.result.message
            + "\n" + MonitorFrame::label() + "判定足：" + MonitorTimeFormatter::formatServerTime(fromState.result.barTime) + " SRV"
            + "\n強弱対象：" + MonitorTimeFormatter::formatServerTime(fromState.result.targetM5BarTime) + " SRV"
            + "\n確認時刻：" + MonitorTimeFormatter::formatServerTime(fromState.result.evaluatedAtSrv) + " SRV"
            + "\n確認処理時間：" + MonitorTimeFormatter::formatDuration(fromState.result.durationMs);
        if (fromProgress.isActive(fromState.canonicalSymbolName, fromState.symbolName)) {
            text += "\n現在確認中です。判定・処理時間は直前に完了した確認の記録です。";
        } else if (fromState.result.evaluatedAtSrv > 0
                && fromState.lastAttemptBarTime != fromProgress.targetBarTime) {
            text += "\n前回の対象足の結果です。現在の対象" + MonitorFrame::label() + "の結果ではありません。";
        }

        if (fromState.lastEntryTime > 0) {
            string direction = "SELL";
            if (fromState.lastEntryIsBuy) {
                direction = "BUY";
            }

            text += "\n直近成立 " + direction + "：" + MonitorTimeFormatter::formatJapanTime(fromState.lastEntryTime)
                + " JST\n直近成立：" + MonitorTimeFormatter::formatServerTime(fromState.lastEntryTime) + " SRV";
        }

        text += "\n直近の表示処理結果（自動／手動）：" + fromState.chartStatus.getText()
            + "\n表示結果は処理時点の記録です。手動で閉じても保持します。";
        if (fromState.result.status == ZIGZAG_MONITOR_ENTRY) {
            text += "\n表示優先度：" + fromState.result.priority.getReason();
        }

        return text;
    }
};

#endif // MSTNG_MONITOR_ENTRY_FORMATTER_MQH
