//+------------------------------------------------------------------+
//|                                   M5ObservationSelectionTime.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_SELECTION_TIME_MQH
#define MSTNG_M5_OBSERVATION_SELECTION_TIME_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Util\TimeJapanUtil.mqh>

/**
 * 保存観測の選択線に、足の開始日時を日本時間とサーバー時間の2段で表示する。
 * 選択足と表示範囲が変わったときだけ位置を計算し、両行で共有する。
 */
class M5ObservationSelectionTime {
public:
    /**
     * 未選択の状態で開始する。
     */
    M5ObservationSelectionTime() {
        this.reset();
    }

    /**
     * スクロール・拡大縮小・新規足で表示範囲が変わったか確認する。
     */
    bool needsLayout() {
        return this.bar > 0 && this.revision != DrawChartViewCache::getRangeRevision();
    }

    /**
     * 選択線の実際の位置に合わせる。画面外の時刻を画面端には表示しない。
     * @return 表示が変わった場合true。
     */
    bool sync(const string fromPrefix, const datetime fromBar) {
        if (fromPrefix == "" || (this.bar == fromBar && !this.needsLayout())) {
            return false;
        }

        string name = fromPrefix + "SelectionTime";
        if (fromBar <= 0) {
            return this.remove(name);
        }

        bool changedBar = this.bar != fromBar;
        this.bar = fromBar;
        this.revision = DrawChartViewCache::getRangeRevision();
        int width = (int)DrawChartViewCache::getInteger(0, CHART_WIDTH_IN_PIXELS, 0);
        int height = (int)DrawChartViewCache::getInteger(0, CHART_HEIGHT_IN_PIXELS, 0);
        int dpi = (int)TerminalInfoInteger(TERMINAL_SCREEN_DPI);
        if (dpi <= 0) {
            dpi = 96;
        }

        int boxWidth = (int)MathRound(128.0 * dpi / 96);
        int boxHeight = (int)MathRound(22.0 * dpi / 96);
        // 時間目盛りと右下の操作ボタンの上に配置する。
        int top = height - 50 - 2 * boxHeight;
        if (width < boxWidth || top < 0) {
            return this.hide(name);
        }

        double minimum = DrawChartViewCache::getDouble(0, CHART_PRICE_MIN, 0);
        double maximum = DrawChartViewCache::getDouble(0, CHART_PRICE_MAX, 0);
        int center = 0;
        int ignored = 0;
        if (maximum <= minimum || !DrawSyncTiming::project(0, 0, fromBar, (minimum + maximum) / 2, center, ignored)) {
            // 未確定の画面で取得に失敗したら、次回の更新で再試行する。
            this.revision = -1;

            return this.hide(name);
        }

        if (center < 0 || center >= width) {
            return this.hide(name);
        }

        int left = MathMax(0, MathMin(width - boxWidth, center - boxWidth / 2));
        bool showRows = !this.visible || !this.created[0] || !this.created[1];
        bool resized = !this.visible || this.drawnWidth != boxWidth;
        bool moved = resized || this.drawnLeft != left || this.drawnTop != top;
        if (!changedBar && !moved && !showRows) {
            return false;
        }

        for (int i = 0; i < 2; i++) {
            string row = this.rowName(name, i);
            bool fresh = !this.created[i];
            if (fresh) {
                if (!this.create(row, i)) {
                    this.revision = -1;

                    return this.hide(name);
                }

                this.created[i] = true;
            }

            bool sized = !fresh && !resized;
            if (!sized) {
                sized = ObjectSetInteger(0, row, OBJPROP_XSIZE, boxWidth)
                    && ObjectSetInteger(0, row, OBJPROP_YSIZE, boxHeight);
            }

            bool placed = !fresh && !moved;
            if (!placed) {
                placed = ObjectSetInteger(0, row, OBJPROP_XDISTANCE, left)
                    && ObjectSetInteger(0, row, OBJPROP_YDISTANCE, top + i * boxHeight);
            }

            bool updateText = fresh || changedBar || !this.visible;
            if (!sized || !placed || (updateText && !ObjectSetString(0, row, OBJPROP_TEXT, this.formatTime(fromBar, i)))) {
                this.revision = -1;

                return this.hide(name);
            }
        }

        if (showRows && !this.setVisibility(name, OBJ_ALL_PERIODS)) {
            this.revision = -1;
            this.visible = true;

            return this.hide(name);
        }

        this.drawnLeft = left;
        this.drawnTop = top;
        this.drawnWidth = boxWidth;
        this.visible = true;

        return true;
    }

    /**
     * 選択中の日時だけが手動削除されたら再生成する。
     */
    bool noticeDeletion(const string fromPrefix, const string fromName) {
        for (int i = 0; i < 2; i++) {
            if (this.created[i] && fromName == this.rowName(fromPrefix + "SelectionTime", i)) {
                this.created[i] = false;
                this.revision = -1;

                return true;
            }
        }

        return false;
    }

private:
    /** 選択線のサーバー時刻。 */
    datetime bar;

    /** 最後に位置を計算した表示範囲の世代。 */
    long revision;

    /** 上段JSTと下段SVRの作成状態。 */
    bool created[2];

    /** 日時欄を表示している場合true。 */
    bool visible;

    /** 日時欄の左端。 */
    int drawnLeft;

    /** 日時欄の上端。 */
    int drawnTop;

    /** DPIに合わせた日時欄の幅。 */
    int drawnWidth;

    /**
     * 描画状態を破棄する。
     */
    void reset() {
        this.bar = 0;
        this.revision = -1;
        this.created[0] = false;
        this.created[1] = false;
        this.visible = false;
    }

    /**
     * 上段の既存名を維持し、下段だけに識別子を追加する。
     */
    string rowName(const string fromName, const int fromRow) {
        if (fromRow == 0) {
            return fromName;
        }

        return fromName + "Svr";
    }

    /**
     * 上段は対象日の夏時間を考慮し、下段は足のサーバー時刻をそのまま使う。
     */
    string formatTime(const datetime fromBar, const int fromRow) {
        datetime time = fromBar;
        string zone = "SVR ";
        if (fromRow == 0) {
            time = TimeJapanUtil::getJapanTime(fromBar);
            zone = "JST ";
        }

        string stamp = TimeToString(time, TIME_DATE | TIME_MINUTES);

        return zone + StringSubstr(stamp, 5, 2) + "/" + StringSubstr(stamp, 8);
    }

    /**
     * 片方の行で失敗しても、もう一方の表示設定を試みる。
     */
    bool setVisibility(const string fromName, const int fromPeriods) {
        bool success = true;
        for (int i = 0; i < 2; i++) {
            if (this.created[i] && !ObjectSetInteger(0, this.rowName(fromName, i), OBJPROP_TIMEFRAMES, fromPeriods)) {
                success = false;
            }
        }

        return success;
    }

    /**
     * 表示範囲外の間は両行を非表示で保持する。
     */
    bool hide(const string fromName) {
        if (!this.visible) {
            return false;
        }

        if (!this.setVisibility(fromName, OBJ_NO_PERIODS)) {
            this.revision = -1;

            return false;
        }

        this.visible = false;

        return true;
    }

    /**
     * 選択解除時に両行を削除する。失敗した行だけ次回に再試行する。
     */
    bool remove(const string fromName) {
        bool removed = false;
        for (int i = 0; i < 2; i++) {
            if (this.created[i] && ObjectDelete(0, this.rowName(fromName, i))) {
                this.created[i] = false;
                removed = true;
            }
        }

        if (this.created[0] || this.created[1]) {
            this.revision = -1;
        } else {
            this.reset();
        }

        return removed;
    }

    /**
     * 日時欄の1行を非表示で準備し、両行の配置が済んでから表示する。
     */
    bool create(const string fromName, const int fromRow) {
        string tooltip = "選択足の開始日時（サーバー時間）";
        if (fromRow == 0) {
            tooltip = "選択足の開始日時（日本時間）";
        }

        if (!ObjectCreate(0, fromName, OBJ_EDIT, 0, 0, 0.0)) {
            return false;
        }

        if (!ObjectSetInteger(0, fromName, OBJPROP_TIMEFRAMES, OBJ_NO_PERIODS)
                || !ObjectSetInteger(0, fromName, OBJPROP_CORNER, CORNER_LEFT_UPPER)
                || !ObjectSetInteger(0, fromName, OBJPROP_ALIGN, ALIGN_CENTER)
                || !ObjectSetInteger(0, fromName, OBJPROP_READONLY, true)
                || !ObjectSetInteger(0, fromName, OBJPROP_SELECTABLE, false)
                || !ObjectSetInteger(0, fromName, OBJPROP_HIDDEN, true)
                || !ObjectSetInteger(0, fromName, OBJPROP_BACK, false)
                || !ObjectSetInteger(0, fromName, OBJPROP_COLOR, clrBlack)
                || !ObjectSetInteger(0, fromName, OBJPROP_BGCOLOR, clrYellow)
                || !ObjectSetInteger(0, fromName, OBJPROP_BORDER_COLOR, clrYellow)
                || !ObjectSetInteger(0, fromName, OBJPROP_FONTSIZE, 10)
                || !ObjectSetString(0, fromName, OBJPROP_FONT, "MS Gothic")
                || !ObjectSetString(0, fromName, OBJPROP_TOOLTIP, tooltip)) {
            ObjectDelete(0, fromName);

            return false;
        }

        return true;
    }
};

#endif // MSTNG_M5_OBSERVATION_SELECTION_TIME_MQH
