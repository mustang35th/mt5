#ifndef MSTNG_DRAW_ZIGZAG_ELLIOT_ALERT_LIST_MQH
#define MSTNG_DRAW_ZIGZAG_ELLIOT_ALERT_LIST_MQH

#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>

/**
 * 絞り込み済みアラートをページ単位で表示する。保存データの検索や詳細読込は行わない。
 */
class DrawZigZagElliotAlertList {
public:
    /**
     * 描画の所有範囲を設定し、閉じた状態で初期化する。
     */
    DrawZigZagElliotAlertList(const long fromChartId, const string fromPrefix) {
        this.chartId = fromChartId;
        this.prefix = fromPrefix;
        this.visible = false;
        this.firstIndex = 0;
        this.pageSize = 10;
        this.total = 0;
        this.rowsVisible = false;
    }

    /**
     * 一覧を開いているか返す。
     */
    bool isVisible() { return this.visible; }

    /**
     * 一覧を閉じ、所有する描画だけを消す。
     */
    void close() {
        this.visible = false;
        ObjectsDeleteAll(this.chartId, this.prefix);
    }

    /**
     * 選択中のアラートを含むページで開く。開いている場合は閉じる。
     */
    void toggle(const int fromSelectedIndex) {
        if (this.visible) {
            this.close();
            return;
        }

        this.visible = true;
        this.focus(fromSelectedIndex);
    }

    /**
     * 選択移動・絞り込み変更後のページ位置を合わせる。
     */
    void focus(const int fromSelectedIndex) {
        this.firstIndex = 0;
        if (fromSelectedIndex >= 0) {
            this.firstIndex = fromSelectedIndex / this.pageSize * this.pageSize;
        }
    }

    /**
     * 一覧内の操作を処理する。行選択時だけ一覧内の位置を返す。
     * @param fromIndex 選択位置。前後ページ・閉じる操作では-1。
     * @return 所有するオブジェクトへのクリックならtrue。
     */
    bool onObjectClick(const string fromName, int &fromIndex) {
        fromIndex = -1;
        if (!this.visible || StringFind(fromName, this.prefix) != 0) {
            return false;
        }

        string action = StringSubstr(fromName, StringLen(this.prefix));
        if (action == "Close") {
            this.close();
        } else if (action == "Previous" && this.rowsVisible && this.firstIndex > 0) {
            this.firstIndex = MathMax(0, this.firstIndex - this.pageSize);
        } else if (action == "Next" && this.rowsVisible && this.firstIndex + this.pageSize < this.total) {
            this.firstIndex += this.pageSize;
        } else if (this.rowsVisible && StringFind(action, "Row-") == 0) {
            for (int i = this.firstIndex; i < MathMin(this.total, this.firstIndex + this.pageSize); i++) {
                if (StringFind(action, "Row-" + IntegerToString(i) + "-") == 0) {
                    fromIndex = i;
                    this.close();
                    break;
                }
            }
        }

        return true;
    }

    /**
     * 操作パネルの右隣へ下端を揃えて描画する。右側に収まらない場合は操作パネルの上へ置く。
     */
    void draw(const ZigZagElliotAlertHistoryMarker &fromMarkers[], const int fromSelectedIndex,
            const int fromControlsRight, const int fromControlsTop) {
        if (!this.visible) {
            return;
        }

        int chartWidth = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);
        int chartHeight = (int)ChartGetInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        int left = fromControlsRight + 10;
        int availableWidth = chartWidth - left - 12;
        int availableHeight = chartHeight - 24;
        bool aboveControls = availableWidth < 536;
        if (aboveControls) {
            left = 12;
            availableWidth = chartWidth - 24;
            availableHeight = fromControlsTop - 22;
        }

        int width = (int)MathMin(660, MathMax(200, availableWidth));
        this.pageSize = (int)MathMin(10, MathMax(1, (availableHeight - 104) / 26));
        this.total = ArraySize(fromMarkers);
        this.firstIndex = this.firstIndex / this.pageSize * this.pageSize;
        int lastPage = 0;
        if (this.total > 0) {
            lastPage = (this.total - 1) / this.pageSize * this.pageSize;
        }

        this.firstIndex = MathMin(this.firstIndex, lastPage);
        int count = (int)MathMin(this.pageSize, this.total - this.firstIndex);
        this.rowsVisible = availableWidth >= 536 && availableHeight >= 130;
        if (!this.rowsVisible) {
            count = 0;
        }

        // 共通表が後から再作成されても、この一時一覧を手前に置く。
        ObjectsDeleteAll(this.chartId, this.prefix);
        int height = 104 + count * 26;
        int top = (int)MathMax(12, chartHeight - height - 12);
        if (aboveControls) {
            top = (int)MathMax(12, fromControlsTop - height - 10);
        }

        this.box("Background", "", left, top, width, height, C'25,31,41', 200, false);
        this.text("Title", "アラート一覧 / 絞り込み結果 " + IntegerToString(this.total) + "件",
            left + 12, top + 10, clrWhite);
        this.box("Close", "閉じる", left + width - 72, top + 6, 60, 25, C'55,55,55', 210, true);

        int contentWidth = width - 24;
        double positions[] = {0.0, 0.11, 0.46, 0.59, 0.74, 0.86};
        string headings[] = {"Alert ID", "日時(SRV)", "方向", "ENTRY", "M5主波", "補正"};
        if (this.rowsVisible && count > 0) {
            for (int j = 0; j < 6; j++) {
                this.text("Header-" + IntegerToString(j), headings[j],
                    left + 16 + (int)(contentWidth * positions[j]), top + 40, clrSilver);
            }

            for (int i = 0; i < count; i++) {
                int index = this.firstIndex + i;
                string row = "Row-" + IntegerToString(index) + "-";
                color background = C'35,40,48';
                if (index == fromSelectedIndex) {
                    background = C'30,85,140';
                }

                int rowTop = top + 60 + i * 26;
                this.box(row + "Background", "", left + 12, rowTop, contentWidth, 25, background, 210, true);
                string values[6];
                values[0] = IntegerToString(fromMarkers[index].alertId);
                values[1] = TimeToString(fromMarkers[index].barTime, TIME_DATE | TIME_SECONDS);
                values[2] = fromMarkers[index].side;
                values[3] = "不明";
                if (fromMarkers[index].isEntry == 1) {
                    values[3] = "成立";
                } else if (fromMarkers[index].isEntry == 0) {
                    values[3] = "不成立";
                }

                values[4] = "不明";
                values[5] = "不明";
                if (fromMarkers[index].correctionStatus == "APPLIED" || fromMarkers[index].correctionStatus == "NONE") {
                    values[5] = "なし";
                    if (fromMarkers[index].correctionStatus == "APPLIED") {
                        values[5] = "あり";
                    }

                    if (fromMarkers[index].waves[6].wave != "") {
                        values[4] = fromMarkers[index].waves[6].wave;
                    }
                }

                for (int j = 0; j < 6; j++) {
                    this.text(row + IntegerToString(j), values[j],
                        left + 16 + (int)(contentWidth * positions[j]), rowTop + 5, clrWhite);
                }
            }
        } else {
            string message = "絞り込み条件に一致するアラートはありません。";
            if (!this.rowsVisible) {
                message = "一覧を見るにはチャートを広げてください。";
            }

            this.text("Message", message, left + 12, top + 43, clrSilver);
        }

        int footer = top + height - 32;
        this.box("Previous", "前ページ", left + 12, footer, 80, 25, C'55,55,55', 210,
            this.rowsVisible && this.firstIndex > 0);
        this.box("Next", "次ページ", left + 98, footer, 80, 25, C'55,55,55', 210,
            this.rowsVisible && this.firstIndex + this.pageSize < this.total);
        string range = "0件";
        if (count > 0) {
            range = IntegerToString(this.firstIndex + 1) + "〜" + IntegerToString(this.firstIndex + count)
                + " / " + IntegerToString(this.total) + "件";
        }

        this.text("Range", range, left + 192, footer + 5, clrSilver);
    }

private:
    /** 描画対象チャート。 */
    long chartId;

    /** 所有する一覧オブジェクトの接頭辞。 */
    string prefix;

    /** 一覧を開いている場合true。 */
    bool visible;

    /** 表示ページの先頭位置。 */
    int firstIndex;

    /** 画面に収まる一ページの行数。 */
    int pageSize;

    /** 絞り込み後の総件数。 */
    int total;

    /** 行とページ移動を表示できる大きさか。 */
    bool rowsVisible;

    /**
     * 背景とクリック対象のボタンを描く。文字のない行もクリック対象になる。
     */
    void box(const string fromName, const string fromText, const int fromX, const int fromY,
            const int fromWidth, const int fromHeight, const color fromColor,
            const long fromZOrder, const bool fromEnabled) {
        string name = this.prefix + fromName;
        ObjectCreate(this.chartId, name, OBJ_BUTTON, 0, 0, 0);
        ObjectSetInteger(this.chartId, name, OBJPROP_XDISTANCE, fromX);
        ObjectSetInteger(this.chartId, name, OBJPROP_YDISTANCE, fromY);
        ObjectSetInteger(this.chartId, name, OBJPROP_XSIZE, fromWidth);
        ObjectSetInteger(this.chartId, name, OBJPROP_YSIZE, fromHeight);
        ObjectSetInteger(this.chartId, name, OBJPROP_BGCOLOR, fromColor);
        ObjectSetInteger(this.chartId, name, OBJPROP_BORDER_COLOR, clrSlateGray);
        color foreground = clrGray;
        if (fromEnabled) {
            foreground = clrWhite;
        }

        ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, foreground);
        ObjectSetInteger(this.chartId, name, OBJPROP_FONTSIZE, 9);
        ObjectSetInteger(this.chartId, name, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, name, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, name, OBJPROP_ZORDER, fromZOrder);
        ObjectSetString(this.chartId, name, OBJPROP_FONT, "MS Gothic");
        ObjectSetString(this.chartId, name, OBJPROP_TEXT, fromText);
        ObjectSetString(this.chartId, name, OBJPROP_TOOLTIP, "\n");
    }

    /**
     * 行上の文字も同じ行のクリックとして扱える名前で描く。
     */
    void text(const string fromName, const string fromText, const int fromX,
            const int fromY, const color fromColor) {
        string name = this.prefix + fromName;
        ObjectCreate(this.chartId, name, OBJ_LABEL, 0, 0, 0);
        ObjectSetInteger(this.chartId, name, OBJPROP_XDISTANCE, fromX);
        ObjectSetInteger(this.chartId, name, OBJPROP_YDISTANCE, fromY);
        ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, fromColor);
        ObjectSetInteger(this.chartId, name, OBJPROP_FONTSIZE, 9);
        ObjectSetInteger(this.chartId, name, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, name, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, name, OBJPROP_ZORDER, 220);
        ObjectSetString(this.chartId, name, OBJPROP_FONT, "MS Gothic");
        ObjectSetString(this.chartId, name, OBJPROP_TEXT, fromText);
        ObjectSetString(this.chartId, name, OBJPROP_TOOLTIP, fromText);
    }
};

#endif
