//+------------------------------------------------------------------+
//|                                    DrawZigZagElliotAlertList.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ZIGZAG_ELLIOT_ALERT_LIST_MQH
#define MSTNG_DRAW_ZIGZAG_ELLIOT_ALERT_LIST_MQH

#include <Mstng\Draw\Cache\DrawChartObjectRegistry.mqh>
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
        this.pageInputRefresh = true;
        this.pageError = "";
    }

    /**
     * 一覧を開いているか返す。
     */
    bool isVisible() { return this.visible; }

    /**
     * 入力欄へのクリックでは再描画せず、編集開始をそのまま処理する。
     */
    bool isPageInput(const string fromName) {
        return this.visible && fromName == this.prefix + "PageInput";
    }

    /**
     * 一覧を閉じ、所有する描画だけを消す。
     */
    void close() {
        this.visible = false;
        this.objects.clear();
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
        this.pageInputRefresh = true;
        this.pageError = "";
        this.firstIndex = 0;
        if (fromSelectedIndex >= 0) {
            this.firstIndex = fromSelectedIndex / this.pageSize * this.pageSize;
        }
    }

    /**
     * 一覧内の操作を処理する。行選択時だけ一覧内の位置を返す。
     * @param fromIndex 選択位置。ページ移動・閉じる操作では-1。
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
        } else if (action == "First" && this.rowsVisible && this.firstIndex > 0) {
            this.moveToPage(1);
        } else if (action == "Last" && this.rowsVisible && this.firstIndex + this.pageSize < this.total) {
            this.moveToPage(this.getPageCount());
        } else if (action == "Previous" && this.rowsVisible && this.firstIndex > 0) {
            this.moveToPage(this.firstIndex / this.pageSize);
        } else if (action == "Next" && this.rowsVisible && this.firstIndex + this.pageSize < this.total) {
            this.moveToPage(this.firstIndex / this.pageSize + 2);
        } else if (action == "Go" && this.rowsVisible && this.total > 0) {
            string pageText = ObjectGetString(this.chartId, this.prefix + "PageInput", OBJPROP_TEXT);
            int page = this.parsePage(pageText);
            if (page == 0) {
                this.pageError = "ページ番号は1〜" + IntegerToString(this.getPageCount()) + "の整数で入力してください。";
            } else {
                this.moveToPage(page);
            }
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
        int previousPageSize = this.pageSize;
        int previousFirstIndex = this.firstIndex;
        int previousTotal = this.total;
        this.pageSize = (int)MathMin(10, MathMax(1, (availableHeight - 104) / 26));
        this.total = ArraySize(fromMarkers);
        this.firstIndex = this.firstIndex / this.pageSize * this.pageSize;
        int lastPage = 0;
        if (this.total > 0) {
            lastPage = (this.total - 1) / this.pageSize * this.pageSize;
        }

        this.firstIndex = MathMin(this.firstIndex, lastPage);
        if (this.pageSize != previousPageSize || this.firstIndex != previousFirstIndex || this.total != previousTotal) {
            this.pageInputRefresh = true;
            this.pageError = "";
        }

        int count = (int)MathMin(this.pageSize, this.total - this.firstIndex);
        this.rowsVisible = availableWidth >= 536 && availableHeight >= 130;
        if (!this.rowsVisible) {
            count = 0;
        }

        // 残る行と入力欄を再利用し、描画順と入力中のカーソルを維持する。
        this.objects.begin(this.chartId);
        int height = 104 + count * 26;
        int top = (int)MathMax(12, chartHeight - height - 12);
        if (aboveControls) {
            top = (int)MathMax(12, fromControlsTop - height - 10);
        }

        this.box("Background", "", left, top, width, height, C'25,31,41', 200, false);
        this.text("Title", "アラート一覧 / 絞り込み結果 " + IntegerToString(this.total) + "件",
            left + 12, top + 10, clrWhite);
        if (this.pageError != "") {
            ObjectSetString(this.chartId, this.prefix + "Title", OBJPROP_TEXT, this.pageError);
            ObjectSetString(this.chartId, this.prefix + "Title", OBJPROP_TOOLTIP, this.pageError);
            ObjectSetInteger(this.chartId, this.prefix + "Title", OBJPROP_COLOR, clrOrange);
        }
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
        if (!this.rowsVisible) {
            ObjectDelete(this.chartId, this.prefix + "PageInput");
            this.pageInputRefresh = true;
            this.objects.finish();
            return;
        }

        this.box("First", "先頭", left + 12, footer, 48, 25, C'55,55,55', 210,
            this.rowsVisible && this.firstIndex > 0);
        this.box("Previous", "前", left + 66, footer, 42, 25, C'55,55,55', 210,
            this.rowsVisible && this.firstIndex > 0);
        this.drawPageInput(left + 114, footer);
        this.text("PageCount", "/ " + IntegerToString(this.getPageCount()) + "ページ",
            left + 180, footer + 5, clrSilver);
        this.box("Go", "移動", left + width - 162, footer, 48, 25, C'55,55,55', 210,
            this.total > 0);
        this.box("Next", "次", left + width - 108, footer, 42, 25, C'55,55,55', 210,
            this.rowsVisible && this.firstIndex + this.pageSize < this.total);
        this.box("Last", "最後", left + width - 60, footer, 48, 25, C'55,55,55', 210,
            this.rowsVisible && this.firstIndex + this.pageSize < this.total);
        this.objects.finish();
    }

private:
    /** 入力欄以外の描画要素を再利用する所有一覧。 */
    DrawChartObjectRegistry objects;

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

    /** ページ移動・件数や行数の変更後に入力欄を現在ページへ合わせる場合true。 */
    bool pageInputRefresh;

    /** 不正なページ指定の理由。選択アラートと表示ページは維持する。 */
    string pageError;

    /**
     * 現在の一ページの行数に応じた総ページ数を返す。0件は0ページ。
     */
    int getPageCount() {
        if (this.total <= 0) {
            return 0;
        }

        return (this.total - 1) / this.pageSize + 1;
    }

    /**
     * ページ番号を検証する。空欄・小数・符号・範囲外は0を返す。
     */
    int parsePage(string fromText) {
        StringTrimLeft(fromText);
        StringTrimRight(fromText);
        int pageCount = this.getPageCount();
        int page = 0;
        for (int i = 0; i < StringLen(fromText); i++) {
            int digit = StringGetCharacter(fromText, i) - '0';
            if (digit < 0 || digit > 9 || page > pageCount / 10
                    || (page == pageCount / 10 && digit > pageCount % 10)) {
                return 0;
            }

            page = page * 10 + digit;
        }

        return page;
    }

    /**
     * 一覧だけを指定ページへ移動する。選択アラートや詳細は変更しない。
     */
    void moveToPage(const int fromPage) {
        if (fromPage < 1 || fromPage > this.getPageCount()) {
            return;
        }

        this.firstIndex = (fromPage - 1) * this.pageSize;
        this.pageInputRefresh = true;
        this.pageError = "";
    }

    /**
     * ページ入力を配置する。再描画だけでは入力文字やカーソルを変更しない。
     */
    void drawPageInput(const int fromX, const int fromY) {
        string name = this.prefix + "PageInput";
        if (ObjectFind(this.chartId, name) < 0) {
            ObjectCreate(this.chartId, name, OBJ_EDIT, 0, 0, 0);
            this.pageInputRefresh = true;
        }

        if (this.pageInputRefresh) {
            int page = 0;
            if (this.total > 0) {
                page = this.firstIndex / this.pageSize + 1;
            }

            ObjectSetString(this.chartId, name, OBJPROP_TEXT, IntegerToString(page));
            this.pageInputRefresh = false;
        }

        ObjectSetInteger(this.chartId, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
        ObjectSetInteger(this.chartId, name, OBJPROP_XDISTANCE, fromX);
        ObjectSetInteger(this.chartId, name, OBJPROP_YDISTANCE, fromY);
        ObjectSetInteger(this.chartId, name, OBJPROP_XSIZE, 60);
        ObjectSetInteger(this.chartId, name, OBJPROP_YSIZE, 25);
        ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, clrWhite);
        ObjectSetInteger(this.chartId, name, OBJPROP_BGCOLOR, C'35,35,35');
        ObjectSetInteger(this.chartId, name, OBJPROP_BORDER_COLOR, clrSlateGray);
        ObjectSetInteger(this.chartId, name, OBJPROP_FONTSIZE, 9);
        ObjectSetInteger(this.chartId, name, OBJPROP_ALIGN, ALIGN_RIGHT);
        ObjectSetInteger(this.chartId, name, OBJPROP_READONLY, this.total == 0);
        ObjectSetInteger(this.chartId, name, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, name, OBJPROP_HIDDEN, true);
        ObjectSetInteger(this.chartId, name, OBJPROP_ZORDER, 230);
        ObjectSetString(this.chartId, name, OBJPROP_FONT, "MS Gothic");
        ObjectSetString(this.chartId, name, OBJPROP_TOOLTIP, "ページ番号を入力し、移動ボタンで表示します。");
    }

    /**
     * 背景とクリック対象のボタンを描く。文字のない行もクリック対象になる。
     */
    void box(const string fromName, const string fromText, const int fromX, const int fromY,
            const int fromWidth, const int fromHeight, const color fromColor,
            const long fromZOrder, const bool fromEnabled) {
        string name = this.prefix + fromName;
        if (!this.objects.ensure(name, OBJ_BUTTON)) {
            return;
        }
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
        if (!this.objects.ensure(name, OBJ_LABEL)) {
            return;
        }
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
