//+------------------------------------------------------------------+
//|                                    ZigZagElliotMonitorLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_MONITOR_LAYOUT_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_MONITOR_LAYOUT_MQH

#include <Mstng\Indicator\ZigZagElliotMonitor\ZigZagElliotMonitorFrame.mqh>

/**
 * 監視一覧の列幅・行数・ボタンとフッターの配置を計算し、入力が同じ間は保持する。
 */
class ZigZagElliotMonitorLayout {
public:
    /** 計算済みレイアウトの画面サイズ・対象数・文字サイズ・表示モード・DPI。 */
    string layoutInputKey;

    /** 現在のチャート幅に合わせた文字サイズ。 */
    int bodyFontSize;

    /** パネルの左位置。 */
    int panelLeft;

    /** パネルの上位置。 */
    int panelTop;

    /** パネルの横幅。 */
    int panelWidth;

    /** パネルの高さ。 */
    int panelHeight;

    /** パネル内の文字領域の左位置。 */
    int contentLeft;

    /** パネル内の文字領域の幅。 */
    int contentWidth;

    /** タイトルの表示可能幅。 */
    int titleWidth;

    /** 表示切替ボタンの左位置。 */
    int viewButtonLeft;

    /** 監視ボタンの左位置。 */
    int monitorButtonLeft;

    /** 自動表示ボタンの左位置。 */
    int autoButtonLeft;

    /** ENTRY優先切替ボタンの左位置。 */
    int entryPriorityButtonLeft;

    /** 上部ボタンの上位置。 */
    int buttonTop;

    /** 上部ボタンの横幅。 */
    int buttonWidth;

    /** 列見出しの上位置。 */
    int headerTop;

    /** 並び順選択行の上位置。 */
    int sortTop;

    /** 監視対象選択行の上位置。 */
    int targetTop;

    /** 最初のデータ行の上位置。 */
    int rowsTop;

    /** 下部の集計表示の上位置。 */
    int footerTop;

    /** データ行の高さ。 */
    int rowHeight;

    /** チャートの高さ内へ表示できる行数。 */
    int visibleRowCount;

    /** 両方の表示で通貨ペアの左側に確保する行番号列の横幅。 */
    int rowNumberWidth;

    /** 既存列IDを維持した14列それぞれの左位置。 */
    int columnLeft[14];

    /** 既存列IDを維持した14列それぞれの横幅。 */
    int columnWidth[14];

    /**
     * チャート幅内で列とボタンを配置し、高さ不足の場合は行高と表示行数を調整する。
     *
     * @return 再計算で見出しの配置を無効化する場合true。
     */
    bool updateLayout(const long fromChartId, const int fromStateCount, const int fromFontSize,
            const bool fromDetailView) {
        int chartWidth = (int)ChartGetInteger(fromChartId, CHART_WIDTH_IN_PIXELS, 0);
        int chartHeight = (int)ChartGetInteger(fromChartId, CHART_HEIGHT_IN_PIXELS, 0);
        string key = StringFormat("%d|%d|%d|%d|%d|%d", chartWidth, chartHeight,
            fromStateCount, fromFontSize, (int)fromDetailView,
            (int)TerminalInfoInteger(TERMINAL_SCREEN_DPI));
        if (this.layoutInputKey == key) {
            return false;
        }

        this.layoutInputKey = "";
        if (chartWidth > 0 && chartHeight > 0) {
            this.layoutInputKey = key;
        }

        chartWidth = (int)MathMax(1, chartWidth);
        chartHeight = (int)MathMax(1, chartHeight);
        this.panelLeft = (int)MathMin(10, chartWidth / 20);
        this.panelTop = (int)MathMin(10, chartHeight / 20);
        this.panelWidth = (int)MathMax(1, MathMin(1400, chartWidth - this.panelLeft * 2));
        int padding = (int)MathMin(12, this.panelWidth / 10);
        this.contentLeft = this.panelLeft + padding;
        this.contentWidth = (int)MathMax(1, this.panelWidth - padding * 2);
        this.bodyFontSize = fromFontSize;
        if (this.panelWidth < 720) {
            this.bodyFontSize = (int)MathMin(this.bodyFontSize, 8);
        }

        if (this.panelWidth < 440) {
            this.bodyFontSize = (int)MathMin(this.bodyFontSize, 7);
        }

        this.buttonWidth = 116;
        this.buttonTop = this.panelTop + 10;
        this.entryPriorityButtonLeft = this.contentLeft + this.contentWidth - this.buttonWidth;
        this.autoButtonLeft = this.entryPriorityButtonLeft - this.buttonWidth - 8;
        this.monitorButtonLeft = this.autoButtonLeft - this.buttonWidth - 8;
        this.viewButtonLeft = this.monitorButtonLeft - this.buttonWidth - 8;
        this.titleWidth = this.viewButtonLeft - this.contentLeft - 12;
        if (this.panelWidth < 760) {
            int buttonGap = (int)MathMin(8, this.contentWidth / 20);
            this.buttonWidth = (int)MathMax(1, (this.contentWidth - buttonGap * 3) / 4);
            this.buttonTop = this.panelTop + 39;
            this.viewButtonLeft = this.contentLeft;
            this.monitorButtonLeft = this.viewButtonLeft + this.buttonWidth + buttonGap;
            this.autoButtonLeft = this.monitorButtonLeft + this.buttonWidth + buttonGap;
            this.entryPriorityButtonLeft = this.autoButtonLeft + this.buttonWidth + buttonGap;
            this.titleWidth = this.contentWidth;
        }

        this.targetTop = this.buttonTop + 34;
        this.sortTop = this.targetTop;
        if (this.panelWidth < 760) {
            this.sortTop += 34;
        }

        this.headerTop = this.sortTop + 34;
        this.rowsTop = this.headerTop + 27;
        int availableHeight = (int)MathMax(0, chartHeight - this.rowsTop - 94);
        this.rowHeight = (int)MathMax(24, this.bodyFontSize * 2 + 4);
        if (fromStateCount > 0 && availableHeight < fromStateCount * this.rowHeight) {
            this.rowHeight = (int)MathMax(MathMax(18, this.bodyFontSize * 2), availableHeight / fromStateCount);
        }

        this.visibleRowCount = (int)MathMin(fromStateCount, availableHeight / this.rowHeight);
        this.footerTop = this.rowsTop + (int)MathMax(1, this.visibleRowCount) * this.rowHeight + 12;
        this.panelHeight = (int)MathMin(chartHeight - this.panelTop,
            this.footerTop - this.panelTop + 80);
        this.rowNumberWidth = (int)MathMin(this.bodyFontSize * 3 + 5, this.contentWidth / 10);
        int dataLeft = this.contentLeft + this.rowNumberWidth;
        int dataWidth = this.contentWidth - this.rowNumberWidth;
        this.columnWidth[7] = (int)MathMin(dataWidth, MathMin(76, MathMax(40, dataWidth / 10)));
        int textWidth = dataWidth - this.columnWidth[7];
        if (fromDetailView) {
            this.prepareDetailColumns(dataLeft, textWidth);

            return true;
        }

        int directionBudget = (int)MathMin(textWidth, dataWidth * 28 / 100);
        int directionCount = MonitorFrame::directionCount();
        int directionWidth = (int)MathMin(this.bodyFontSize * 6, directionBudget / directionCount);
        this.columnWidth[2] = directionWidth;
        for (int i = 9; i < 14; i++) {
            this.columnWidth[i] = directionWidth;
        }

        if (_Period == PERIOD_M5) {
            this.columnWidth[13] = 0;
        }

        textWidth -= directionWidth * directionCount;
        this.columnWidth[8] = textWidth * 13 / 100;
        textWidth -= this.columnWidth[8];
        this.columnWidth[0] = textWidth * 13 / 94;
        this.columnWidth[1] = textWidth * 16 / 94;
        this.columnWidth[3] = textWidth * 12 / 94;
        this.columnWidth[4] = textWidth * 12 / 94;
        this.columnWidth[5] = textWidth * 23 / 94;
        this.columnWidth[6] = textWidth - this.columnWidth[0] - this.columnWidth[1]
            - this.columnWidth[3] - this.columnWidth[4] - this.columnWidth[5];
        int displayOrder[14] = {0, 1, 2, 9, 10, 11, 12, 13, 8, 3, 4, 5, 6, 7};
        int nextLeft = dataLeft;
        for (int i = 0; i < 14; i++) {
            int columnIndex = displayOrder[i];
            this.columnLeft[columnIndex] = nextLeft;
            nextLeft += this.columnWidth[columnIndex];
        }

        return true;
    }

private:
    /**
     * 判定内訳の見出しと値に共通の列幅を設定する。操作ボタンは常に右端に置く。
     */
    void prepareDetailColumns(const int fromLeft, const int fromTextWidth) {
        int displayOrder[10] = {0, 1, 2, 8, 3, 4, 9, 10, 6, 5};
        int widths[10] = {9, 16, 10, 10, 12, 12, 7, 7, 8, 9};
        int percent = 0;
        int left = fromLeft;
        for (int i = 0; i < ArraySize(displayOrder); i++) {
            int column = displayOrder[i];
            percent += widths[i];
            int right = fromLeft + fromTextWidth * percent / 100;
            this.columnLeft[column] = left;
            this.columnWidth[column] = right - left;
            left = right;
        }

        this.columnLeft[7] = left;
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_MONITOR_LAYOUT_MQH
