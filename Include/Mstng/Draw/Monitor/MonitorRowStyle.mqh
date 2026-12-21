//+------------------------------------------------------------------+
//|                                              MonitorRowStyle.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MONITOR_ROW_STYLE_MQH
#define MSTNG_MONITOR_ROW_STYLE_MQH

#include <Mstng\Indicator\ZigZagElliot\Chart\ElliotEntryBackground.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorProgress.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Scan\ZigZagElliotMonitorSymbolState.mqh>

/**
 * 判定状態と対象足から1行の背景色・状態文字列・文字色を決める。
 * 確認中と前回足は、保持している判定の色より優先する。
 */
struct MonitorRowStyle {
    /** 行の背景色。 */
    color rowColor;

    /** 判定欄の文字色。 */
    color statusColor;

    /** 判定欄の文字列。 */
    string statusText;

    /** 現在確認中の通貨の場合true。 */
    bool active;

    /**
     * 通常表示と判定詳細表示に共通の行スタイルを組み立てる。
     */
    void resolve(const int fromRowIndex, ZigZagElliotMonitorSymbolState *fromState,
            const ZigZagElliotMonitorProgress &fromProgress, const bool fromDetailView) {
        this.rowColor = C'12,15,20';
        if (fromRowIndex % 2 != 0) {
            this.rowColor = C'20,24,31';
        }

        this.statusText = "待機";
        this.statusColor = clrGold;
        ZigZagElliotMonitorJudgmentGroup group = fromState.result.getJudgmentGroup();
        if (group == ZIGZAG_MONITOR_GROUP_ENTRY) {
            this.statusText = "ENTRY";
            this.statusColor = clrHotPink;
            this.rowColor = C'45,23,35';
            if (fromState.result.isBuy) {
                this.statusColor = clrAqua;
                this.rowColor = C'17,38,43';
            }
        } else if (group == ZIGZAG_MONITOR_GROUP_M1 || group == ZIGZAG_MONITOR_GROUP_CONFIRMED
                || group == ZIGZAG_MONITOR_GROUP_OTHER) {
            this.statusText = "不成立";
            this.statusColor = C'158,170,185';
            if (fromState.result.preparationDirection > 0) {
                this.statusColor = clrAqua;
                this.rowColor = ZZE_BACKGROUND_BUY_PREPARING;
            } else if (fromState.result.preparationDirection < 0) {
                this.statusColor = clrHotPink;
                this.rowColor = ZZE_BACKGROUND_SELL_PREPARING;
            } else if (group == ZIGZAG_MONITOR_GROUP_M1) {
                this.statusColor = clrOrange;
            } else if (group == ZIGZAG_MONITOR_GROUP_CONFIRMED) {
                this.statusColor = C'201,211,222';
            }
        } else if (group == ZIGZAG_MONITOR_GROUP_ERROR) {
            this.statusText = "エラー";
            this.statusColor = clrRed;
        }

        if (fromState.result.shortMessage != "") {
            this.statusText = fromState.result.shortMessage;
        }

        if (fromDetailView && fromState.result.details.reason != "") {
            if (fromState.result.preparationDirection != 0) {
                this.statusText += " / " + fromState.result.details.reason;
            } else {
                this.statusText = fromState.result.details.reason;
            }
        }

        this.active = fromProgress.activeSymbol != ""
            && (fromProgress.activeSymbol == fromState.canonicalSymbolName
                || fromProgress.activeSymbol == fromState.symbolName);
        if (this.active) {
            this.statusText = "確認中";
            this.statusColor = C'135,206,250';
            this.rowColor = C'24,42,57';
        } else if (fromState.result.evaluatedAtSrv == 0) {
            this.statusText = "未確認";
            this.statusColor = C'201,211,222';
        } else if (fromState.lastAttemptBarTime != fromProgress.targetBarTime) {
            this.statusText = "前回 " + this.statusText;
            this.statusColor = C'119,132,148';
            this.rowColor = C'12,15,20';
            if (fromRowIndex % 2 != 0) {
                this.rowColor = C'20,24,31';
            }
        }
    }
};

#endif // MSTNG_MONITOR_ROW_STYLE_MQH
