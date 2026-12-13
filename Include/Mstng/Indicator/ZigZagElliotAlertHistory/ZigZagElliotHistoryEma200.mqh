//+------------------------------------------------------------------+
//|                                    ZigZagElliotHistoryEma200.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIGZAG_ELLIOT_HISTORY_EMA200_MQH
#define MSTNG_ZIGZAG_ELLIOT_HISTORY_EMA200_MQH

#include <Mstng\Indicator\Ema200Style.mqh>
#include <Mstng\Indicator\ZigZagElliotAlertHistory\ZigZagElliotAlertHistoryData.mqh>

/**
 * 表示範囲の確定足EMA200と、選択アラートの保存EMA200を区別して描画する。
 * 価格履歴からの再計算値は保存分析やエントリー判定へ反映しない。
 */
class ZigZagElliotHistoryEma200 {
public:
    /**
     * ハンドルと表示範囲のキャッシュを初期化する。
     */
    ZigZagElliotHistoryEma200() {
        this.handle = INVALID_HANDLE;
        this.chartId = 0;
        this.prefix = "";
        this.lastFirst = -1;
        this.lastLast = -1;
        this.lastBarTime = 0;
        this.lastCalculated = -1;
        this.bufferReady = false;
    }

    /**
     * 所有ハンドルと保存値の表示だけを解放する。
     */
    ~ZigZagElliotHistoryEma200() {
        if (this.handle != INVALID_HANDLE) {
            IndicatorRelease(this.handle);
        }

        if (this.prefix != "") {
            ObjectsDeleteAll(this.chartId, this.prefix);
        }
    }

    /**
     * 専用の描画バッファとEMAハンドルを用意する。
     * @return 初期化に成功した場合true。
     */
    bool initialize(const long fromChartId, const string fromPrefix,
            const string fromSymbol, const ENUM_TIMEFRAMES fromTimeFrame) {
        this.chartId = fromChartId;
        this.prefix = fromPrefix;
        this.symbolName = fromSymbol;
        this.timeFrame = fromTimeFrame;
        this.frameLabel = StringSubstr(EnumToString(fromTimeFrame), 7);
        if (!SetIndexBuffer(0, this.buffer, INDICATOR_DATA)) {
            return false;
        }

        ArraySetAsSeries(this.buffer, true);
        PlotIndexSetInteger(0, PLOT_DRAW_TYPE, DRAW_LINE);
        PlotIndexSetInteger(0, PLOT_LINE_COLOR, Ema200Style::getLineColor(fromTimeFrame));
        PlotIndexSetInteger(0, PLOT_LINE_WIDTH, 2);
        PlotIndexSetDouble(0, PLOT_EMPTY_VALUE, EMPTY_VALUE);
        PlotIndexSetString(0, PLOT_LABEL, "EMA200 " + this.frameLabel + "（再計算・確定足）");
        this.handle = iMA(fromSymbol, fromTimeFrame, 200, 0, MODE_EMA, PRICE_CLOSE);

        return this.handle != INVALID_HANDLE;
    }

    /**
     * 初回計算・価格履歴の再取得後にバッファを空にする。
     */
    void reset() {
        ArrayInitialize(this.buffer, EMPTY_VALUE);
        this.bufferReady = true;
        this.lastFirst = -1;
        this.lastLast = -1;
        this.lastBarTime = 0;
    }

    /**
     * 表示中のM5時刻へ、その時点で確定済みのEMAを対応付ける。
     * 取得失敗時は古い曲線を消し、次のタイマーで再試行する。
     * @return 全表示範囲の更新に成功した場合true。
     */
    bool update() {
        if (!this.bufferReady || this.handle == INVALID_HANDLE || ArraySize(this.buffer) < 1) {
            return false;
        }

        int total = ArraySize(this.buffer);
        int first = (int)MathMin(total - 1, ChartGetInteger(this.chartId, CHART_FIRST_VISIBLE_BAR) + 1);
        int width = (int)ChartGetInteger(this.chartId, CHART_WIDTH_IN_BARS);
        int last = MathMax(0, first - width - 2);
        datetime barTime = iTime(this.symbolName, PERIOD_M5, 0);
        int calculated = BarsCalculated(this.handle);
        if (first < last || width <= 0 || barTime <= 0) {
            return false;
        }

        if (first == this.lastFirst && last == this.lastLast
                && barTime == this.lastBarTime && calculated == this.lastCalculated) {
            return true;
        }

        this.clearCurve();
        int count = first - last + 1;
        datetime times[];
        ArraySetAsSeries(times, true);
        if (CopyTime(this.symbolName, PERIOD_M5, last, count, times) != count) {
            return false;
        }

        int newest = iBarShift(this.symbolName, this.timeFrame, times[0], false) + 1;
        int oldest = iBarShift(this.symbolName, this.timeFrame, times[count - 1], false) + 1;
        int sourceTotal = Bars(this.symbolName, this.timeFrame);
        if (newest < 1 || oldest < newest || calculated < sourceTotal
                || sourceTotal - oldest < 200) {
            return false;
        }

        double values[];
        ArraySetAsSeries(values, true);
        int valueCount = oldest - newest + 1;
        if (CopyBuffer(this.handle, 0, newest, valueCount, values) != valueCount) {
            return false;
        }

        int indices[];
        ArrayResize(indices, count);
        for (int i = 0; i < count; i++) {
            int shift = iBarShift(this.symbolName, this.timeFrame, times[i], false) + 1;
            int index = shift - newest;
            if (shift < 1 || index < 0 || index >= valueCount || !this.isPrice(values[index])) {
                return false;
            }

            indices[i] = index;
        }

        // 非同期取得の途中で系列が移動した場合は対応付けをやり直す。
        if (iTime(this.symbolName, PERIOD_M5, 0) != barTime
                || BarsCalculated(this.handle) != calculated) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            this.buffer[last + i] = values[indices[i]];
        }

        this.lastFirst = first;
        this.lastLast = last;
        this.lastBarTime = barTime;
        this.lastCalculated = calculated;
        ChartRedraw(this.chartId);

        return true;
    }

    /**
     * 選択中の分析からEMA保存値を取得し、発生位置付近へ点線を描く。
     * 曲線の再計算値で欠損保存値を補完しない。
     */
    void drawSaved(ZigZagElliotAlertHistorySnapshot &fromSnapshot, const bool fromOriginal) {
        double value = 0;
        if (!fromOriginal && fromSnapshot.correctionStatus == "APPLIED") {
            value = this.findValue(fromSnapshot.correctedTimeFrames);
        } else if (fromSnapshot.originalAvailable) {
            value = this.findValue(fromSnapshot.originalTimeFrames);
        }

        string name = this.prefix + "Saved";
        string label = this.frameLabel + " EMA200（保存値）未記録";
        if (this.isPrice(value)) {
            label = this.frameLabel + " EMA200（保存値）"
                + DoubleToString(value, (int)SymbolInfoInteger(this.symbolName, SYMBOL_DIGITS));
            datetime start = fromSnapshot.alert.currentBarTime;
            datetime end = start + PeriodSeconds(PERIOD_M5) * 12;
            if (ObjectFind(this.chartId, name) < 0) {
                ObjectCreate(this.chartId, name, OBJ_TREND, 0, start, value, end, value);
            }

            ObjectMove(this.chartId, name, 0, start, value);
            ObjectMove(this.chartId, name, 1, end, value);
            ObjectSetInteger(this.chartId, name, OBJPROP_COLOR, Ema200Style::getLineColor(this.timeFrame));
            ObjectSetInteger(this.chartId, name, OBJPROP_STYLE, STYLE_DOT);
            ObjectSetInteger(this.chartId, name, OBJPROP_WIDTH, 1);
            ObjectSetInteger(this.chartId, name, OBJPROP_RAY_LEFT, false);
            ObjectSetInteger(this.chartId, name, OBJPROP_RAY_RIGHT, false);
            ObjectSetInteger(this.chartId, name, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(this.chartId, name, OBJPROP_HIDDEN, true);
            ObjectSetInteger(this.chartId, name, OBJPROP_BACK, true);
            ObjectSetString(this.chartId, name, OBJPROP_TOOLTIP, label + " / 判定時の確定足EMA200");
        } else {
            ObjectDelete(this.chartId, name);
        }

        string textName = this.prefix + "Status";
        if (ObjectFind(this.chartId, textName) < 0) {
            ObjectCreate(this.chartId, textName, OBJ_LABEL, 0, 0, 0);
        }

        ObjectSetInteger(this.chartId, textName, OBJPROP_CORNER, CORNER_RIGHT_LOWER);
        ObjectSetInteger(this.chartId, textName, OBJPROP_ANCHOR, ANCHOR_RIGHT_LOWER);
        ObjectSetInteger(this.chartId, textName, OBJPROP_XDISTANCE, 12);
        ObjectSetInteger(this.chartId, textName, OBJPROP_YDISTANCE, 22);
        ObjectSetInteger(this.chartId, textName, OBJPROP_COLOR, Ema200Style::getLineColor(this.timeFrame));
        ObjectSetInteger(this.chartId, textName, OBJPROP_FONTSIZE, 9);
        ObjectSetInteger(this.chartId, textName, OBJPROP_SELECTABLE, false);
        ObjectSetInteger(this.chartId, textName, OBJPROP_HIDDEN, true);
        ObjectSetString(this.chartId, textName, OBJPROP_FONT, "Meiryo UI");
        ObjectSetString(this.chartId, textName, OBJPROP_TEXT, label + " / 曲線：再計算・確定足");
    }

    /**
     * 選択失敗・検索結果なしの場合に保存値だけを消す。
     */
    void clearSaved() {
        ObjectsDeleteAll(this.chartId, this.prefix);
    }

private:
    /** EMA計算ハンドル。 */
    int handle;

    /** 描画先チャート。 */
    long chartId;

    /** 所有オブジェクトの接頭辞。 */
    string prefix;

    /** 対象銘柄。 */
    string symbolName;

    /** EMAの時間足。 */
    ENUM_TIMEFRAMES timeFrame;

    /** 表示する時間足名。 */
    string frameLabel;

    /** 曲線のインジケーターバッファ。 */
    double buffer[];

    /** 初回OnCalculateでバッファを初期化済みの場合true。 */
    bool bufferReady;

    /** 前回取得範囲の最古バー番号。 */
    int lastFirst;

    /** 前回取得範囲の最新バー番号。 */
    int lastLast;

    /** 前回のM5最新足時刻。 */
    datetime lastBarTime;

    /** 前回のEMA計算済み本数。 */
    int lastCalculated;

    /**
     * 無効値・未記録を価格として使わない。
     */
    bool isPrice(const double fromValue) {
        return MathIsValidNumber(fromValue) && fromValue != EMPTY_VALUE && fromValue > 0;
    }

    /**
     * 指定時間足の保存確定足EMAを取り出す。
     */
    double findValue(ZigZagElliotAlertTimeFrameEntity &fromFrames[]) {
        for (int i = 0; i < ArraySize(fromFrames); i++) {
            if (fromFrames[i].timeFrame == this.timeFrame) {
                return fromFrames[i].ema200Shift1;
            }
        }

        return 0;
    }

    /**
     * 画面移動・取得失敗時に以前の曲線を残さない。
     */
    void clearCurve() {
        if (this.lastBarTime != iTime(this.symbolName, PERIOD_M5, 0)) {
            ArrayInitialize(this.buffer, EMPTY_VALUE);
        } else if (this.lastFirst >= this.lastLast && this.lastLast >= 0) {
            for (int i = this.lastLast; i <= this.lastFirst && i < ArraySize(this.buffer); i++) {
                this.buffer[i] = EMPTY_VALUE;
            }
        }

        this.lastFirst = -1;
        this.lastLast = -1;
    }
};

#endif
