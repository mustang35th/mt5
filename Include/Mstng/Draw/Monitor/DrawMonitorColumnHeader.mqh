//+------------------------------------------------------------------+
//|                                      DrawMonitorColumnHeader.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MONITOR_COLUMN_HEADER_MQH
#define MSTNG_DRAW_MONITOR_COLUMN_HEADER_MQH

#include <Mstng\Draw\Monitor\DrawMonitorObjectRegistry.mqh>
#include <Mstng\Draw\Monitor\ZigZagElliotMonitorLayout.mqh>
#include <Mstng\Indicator\ZigZagElliot\Alert\Policy\ZigZagElliotEntryText.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Selection\ZigZagElliotMonitorSort.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\Selection\ZigZagElliotMonitorSortColumns.mqh>
#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>

/**
 * 表示モードに合わせて列見出しと並び順の案内を描画する。
 */
class DrawMonitorColumnHeader {
public:
    /**
     * ソート対象の見出しをボタンにし、選択列の順序を矢印で表示する。
     */
    static void draw(DrawMonitorObjectRegistry &fromRegistry, ZigZagElliotMonitorLayout &fromLayout,
            const string fromObjectPrefix, const ZigZagElliotMonitorSort &fromSortOrder, const bool fromDetailView) {
        string titles[14] = {"通貨ペア [G]", "判定", "D1", "長中期", "中短期", "直近成立時刻 JST", "表示結果", "操作", "", "H4", "H1", "M15", "M5", "M1"};
        titles[8] = "波動 " + MonitorFrame::waves();
        int count = 8 + MonitorFrame::directionCount();
        if (fromDetailView) {
            count = 11;
            titles[1] = "判定・理由";
            titles[2] = "方向";
            titles[5] = "SP (pips)";
            titles[6] = MonitorFrame::label() + " ZigZag";
            titles[9] = "GMMA T";
            titles[10] = "GMMA C";
        }

        fromRegistry.drawRectangle("Header", fromLayout.panelLeft + 1, fromLayout.headerTop - 4,
            (int)MathMax(1, fromLayout.panelWidth - 2), 27, C'31,39,50', C'31,39,50');
        fromRegistry.drawLabel("HeaderNo", fromLayout.contentLeft, fromLayout.headerTop, fromLayout.rowNumberWidth - 5,
            fromLayout.bodyFontSize, C'179,193,210', "NO", "現在の表示順で上から付けた行番号です。");
        for (int i = 0; i < count; i++) {
            string labelSuffix = "Header" + IntegerToString(i);
            string buttonSuffix = "SortHeader" + IntegerToString(i);
            if (ZigZagElliotMonitorSortColumns::isSelectable(i, fromDetailView)) {
                fromRegistry.removeObject(fromObjectPrefix + labelSuffix);
                string title = titles[i];
                color background = C'31,39,50';
                if (fromSortOrder.getColumnIndex() == i) {
                    background = C'42,75,116';
                    string directionMark = "▼ ";
                    if (fromSortOrder.isAscending()) {
                        directionMark = "▲ ";
                    }

                    title = directionMark + title;
                }

                fromRegistry.drawButton(buttonSuffix, fromLayout.columnLeft[i], fromLayout.headerTop - 3,
                    (int)MathMax(1, fromLayout.columnWidth[i] - 5), title, background,
                    getSortTooltip(fromSortOrder, i), 25, fromLayout.bodyFontSize);
            } else {
                fromRegistry.removeObject(fromObjectPrefix + buttonSuffix);
                string tooltip = titles[i];
                if (fromDetailView) {
                    if (i == 2) {
                        tooltip = MonitorFrame::label() + "判定に採用した売買方向と補正時間足。";
                    } else if (i == 5) {
                        tooltip = "判定時のスプレッド（pips）。上限は" + DoubleToString(MonitorFrame::spreadLimit(), 0) + " pipsです。";
                    } else if (i == 6) {
                        tooltip = MonitorFrame::label() + "の最新ZigZagポイントが追加途中かを確認します。";
                    } else if (i == 9) {
                        tooltip = ZigZagElliotEntryText::gmmaRule(_Period, true);
                    } else if (i == 10) {
                        tooltip = ZigZagElliotEntryText::gmmaRule(_Period, false);
                    }
                } else if (i == 2 || i >= 9) {
                    tooltip += "：補正前の元分析の売買方向です。BUYは水色、SELLはピンクです。"
                        + "\n補は、この足で方向補正が採用された印です。補正後の方向は行のツールチップで確認できます。"
                        + "\n前回" + MonitorFrame::label() + "・確認中の値は灰色で表示します。";
                }

                fromRegistry.drawLabel(labelSuffix, fromLayout.columnLeft[i], fromLayout.headerTop,
                    fromLayout.columnWidth[i] - 5, fromLayout.bodyFontSize, C'179,193,210', titles[i], tooltip);
            }
        }
    }

    /**
     * ソート対象に応じた意味で現在の順序を表示する。
     */
    static string getSortDirectionText(const ZigZagElliotMonitorSort &fromSortOrder) {
        int columnIndex = fromSortOrder.getColumnIndex();
        if (columnIndex == monitorSortSymbol) {
            if (fromSortOrder.isAscending()) {
                return "A→Z";
            }

            return "Z→A";
        }

        if (columnIndex == monitorSortJudgment) {
            if (fromSortOrder.isAscending()) {
                return "優先順";
            }

            return "逆順";
        }

        if (columnIndex == monitorSortLastEntry) {
            if (fromSortOrder.isAscending()) {
                return "古い順";
            }

            return "新しい順";
        }

        if (fromSortOrder.isAscending()) {
            return "小さい順";
        }

        return "大きい順";
    }

    /**
     * 列ごとのソート基準と現在の選択状態を説明する。
     */
    static string getSortTooltip(const ZigZagElliotMonitorSort &fromSortOrder, const int fromColumnIndex) {
        string text = "通貨名で並べ替えます。初回選択はA→Zです。";
        if (fromColumnIndex == monitorSortJudgment) {
            text = "判定状態で並べ替えます。初回選択は優先順です。"
                + "\nENTRY→" + MonitorFrame::label() + "未達（買い準備・売り準備を含む）→確認済み→その他の不成立（強弱・H4 EMA200・H1値幅）→各種待機→エラーの順です。"
                + "\n前回→未確認は昇降とも末尾固定です。同判定は通貨名A→Zです。"
                + "\n確認済みは同一シグナルの確認で、ENTRY成立済みとは限りません。"
                + "\n確認中は保存済みの判定状態を並べ替えに使います。";
        } else if (fromColumnIndex == monitorSortLongMedium || fromColumnIndex == monitorSortMediumShort) {
            text = "現在M5の順位差で並べ替えます。初回選択は大きい順です。"
                + "\n増減矢印はソートに使いません。未取得・前回M5の値は末尾にします。";
        } else if (fromColumnIndex == monitorSortLastEntry) {
            text = "直近成立時刻で並べ替えます。初回選択は新しい順です。"
                + "\n成立記録がない通貨は末尾にします。";
        }

        if (fromSortOrder.getColumnIndex() == fromColumnIndex) {
            string direction = "降順 ▼";
            if (fromSortOrder.isAscending()) {
                direction = "昇順 ▲";
            }

            text += "\n現在の選択：" + direction;
        }

        text += "\nクリックで選択し、同じ見出しを再クリックすると昇順・降順を切り替えます。";
        if (fromSortOrder.isEntryPriority()) {
            text += "\nENTRY優先ON：今回" + MonitorFrame::label() + "のENTRYを先頭にし、各グループ内をこの列で並べます。";
        } else {
            text += "\nENTRY優先OFF：全通貨をこの列で並べます。";
        }

        return text;
    }
};

#endif // MSTNG_DRAW_MONITOR_COLUMN_HEADER_MQH
