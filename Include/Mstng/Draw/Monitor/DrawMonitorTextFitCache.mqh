//+------------------------------------------------------------------+
//|                                      DrawMonitorTextFitCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MONITOR_TEXT_FIT_CACHE_MQH
#define MSTNG_DRAW_MONITOR_TEXT_FIT_CACHE_MQH

#include <Mstng\Draw\Cache\DrawTextFitCache.mqh>

/**
 * Monitorの二分探索による省略規則を維持して、実測幅と省略結果を再利用する。
 * Meiryoのサイズ別に保持し、保存上限・DPI変更の管理は共通キャッシュを使用する。
 */
class DrawMonitorTextFitCache : public DrawTextFitCache {
public:
    /**
     * 計測失敗なしで初期化する。
     */
    DrawMonitorTextFitCache() {
        this.measurementFailed = false;
    }

    /**
     * ラベルと同じフォントの実測幅を返す。失敗時は従来どおり-1。
     */
    int measureTextWidth(const string fromText, const int fromFontSize) {
        if (!this.prepare(fromFontSize)) {
            return -1;
        }

        uint width = 0;
        if (!this.measure(this.getContext(fromFontSize), fromText, width)) {
            this.measurementFailed = true;

            return -1;
        }

        return (int)width;
    }

    /**
     * Monitorの省略結果を再利用する。途中の計測失敗を含む結果は保存しない。
     */
    string fitMonitorText(const string fromText, const int fromWidth, const int fromFontSize) {
        this.measurementFailed = false;
        if (fromText == "" || fromWidth <= 0) {
            return "";
        }

        if (!this.prepare(fromFontSize)) {
            return this.monitorFallback(fromText, fromWidth, fromFontSize);
        }

        string context = this.getContext(fromFontSize);
        string key = "FM:" + IntegerToString(fromWidth) + ":" + context + fromText;
        int index = this.find(key);
        if (index < ArraySize(this.entries) && this.entries[index].key == key) {
            return this.entries[index].text;
        }

        uint width = 0;
        if (!this.measure(context, fromText, width)) {
            this.measurementFailed = true;

            return this.monitorFallback(fromText, fromWidth, fromFontSize);
        }

        if ((int)width <= fromWidth) {
            this.store(key, fromText, 0);

            return fromText;
        }

        if (!this.measure(context, "…", width)) {
            this.measurementFailed = true;

            return "";
        }

        if ((int)width > fromWidth) {
            this.store(key, "", 0);

            return "";
        }

        int leftCount = 0;
        int rightCount = StringLen(fromText);
        while (leftCount < rightCount) {
            int middleCount = leftCount + (rightCount - leftCount + 1) / 2;
            string shortened = StringSubstr(fromText, 0, middleCount) + "…";
            bool measured = this.measure(context, shortened, width);
            if (!measured) {
                this.measurementFailed = true;
            }

            if (measured && (int)width <= fromWidth) {
                leftCount = middleCount;
            } else {
                rightCount = middleCount - 1;
            }
        }

        string result = StringSubstr(fromText, 0, leftCount) + "…";
        if (!this.measurementFailed) {
            this.store(key, result, 0);
        }

        return result;
    }

    /**
     * 直前の計測に失敗し、呼出し元の行を再描画する必要がある場合true。
     */
    bool wasMeasurementFailed() {
        return this.measurementFailed;
    }

private:
    /** 直前の処理でフォント選択・幅計測に失敗した場合true。 */
    bool measurementFailed;

    /**
     * DPI変更を反映し、他の描画が変更したフォントも毎回選択し直す。
     */
    bool prepare(const int fromFontSize) {
        this.measurementFailed = false;
        int currentDpi = (int)TerminalInfoInteger(TERMINAL_SCREEN_DPI);
        if (this.dpi != currentDpi) {
            this.clear();
            this.dpi = currentDpi;
        }

        if (!TextSetFont("Meiryo", -fromFontSize * 10)) {
            this.measurementFailed = true;

            return false;
        }

        return true;
    }

    /**
     * 共通計測キャッシュと同じ形式のフォント条件を返す。
     */
    string getContext(const int fromFontSize) {
        return "6:Meiryo:" + IntegerToString(fromFontSize) + ":";
    }

    /**
     * 計測失敗時のMonitor固有の文字数制限を適用する。
     */
    string monitorFallback(const string fromText, const int fromWidth, const int fromFontSize) {
        int maximumCount = fromWidth / (fromFontSize * 2);

        return StringSubstr(fromText, 0, maximumCount);
    }
};

#endif // MSTNG_DRAW_MONITOR_TEXT_FIT_CACHE_MQH
