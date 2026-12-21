//+------------------------------------------------------------------+
//|                                           DrawChartViewCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_VIEW_CACHE_MQH
#define MSTNG_DRAW_CHART_VIEW_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>

/**
 * 自チャートのメイン窓で取得した情報を描画中に共有する。通常版では画面サイズだけ次の描画にも引き継ぐ。
 * 入れ子は同じ値を参照する。取得失敗時は次の参照で取り直す。
 */
class DrawChartViewCache {
public:
    /**
     * 最も外側の描画開始時にイベント内の情報を破棄する。取得は各項目の初回参照まで待つ。
     */
    DrawChartViewCache() {
        this.active = true;
        if (depth == 0) {
            integerCount = 0;
            doubleCount = 0;
            latest = 0;
            count = 0;
        }

        depth++;
    }

    /**
     * 早期終了でも描画範囲を抜ける。
     */
    ~DrawChartViewCache() {
        this.finish();
    }

    /**
     * 明示的な描画終了とデストラクタが重なっても深さを一度だけ戻す。
     */
    void finish() {
        if (this.active) {
            this.active = false;
            depth--;
        }
    }

    /**
     * 画面変更通知を受け取る通常チャートだけでイベントをまたいで幅・高さを共有する。
     */
    static void setSizeReuse(const bool fromEnabled) {
        reuseSize = fromEnabled;
        invalidate();
    }

    /**
     * 画面変更時と上下FITで表示条件を書き換える直前に無効化する。時系列は引き続き使用できる。
     */
    static void invalidate() {
        viewRevision++;
        integerCount = 0;
        doubleCount = 0;
        savedWidth = 0;
        savedHeight = 0;
    }

    /**
     * 画面変更通知と上下FITによる表示条件の変更を識別する。
     */
    static long getViewRevision() {
        return viewRevision;
    }

    /**
     * 取得失敗時に0を返す形式で整数項目を参照する。
     */
    static long getInteger(const long fromChart, const ENUM_CHART_PROPERTY_INTEGER fromProperty,
            const int fromWindow = 0) {
        long value = 0;
        if (!getInteger(fromChart, fromProperty, fromWindow, value)) {
            return 0;
        }

        return value;
    }

    /**
     * 表示サイズ・可視範囲・縮尺・右余白の設定を共有する。
     */
    static bool getInteger(const long fromChart, const ENUM_CHART_PROPERTY_INTEGER fromProperty,
            const int fromWindow, long &fromValue) {
        if (!isTarget(fromChart, fromWindow)) {
            return DrawSyncTiming::chartInteger(fromChart, fromProperty, fromWindow, fromValue);
        }

        for (int i = 0; i < integerCount; i++) {
            if (integerKeys[i] == fromProperty) {
                fromValue = integerValues[i];

                return true;
            }
        }

        bool sizeProperty = reuseSize && (fromProperty == CHART_WIDTH_IN_PIXELS || fromProperty == CHART_HEIGHT_IN_PIXELS);
        fromValue = 0;
        if (sizeProperty) {
            // 変更通知が欠けても、次の参照で最長5秒ごとに実寸を確認する。
            ulong now = GetTickCount64();
            if ((savedWidth == 0 && savedHeight == 0) || now < sizeTick || now - sizeTick >= 5000) {
                savedWidth = 0;
                savedHeight = 0;
                sizeTick = now;
            }

            if (fromProperty == CHART_WIDTH_IN_PIXELS) {
                fromValue = savedWidth;
            } else {
                fromValue = savedHeight;
            }
        }

        if (fromValue <= 0) {
            if (!DrawSyncTiming::chartInteger(fromChart, fromProperty, fromWindow, fromValue)) {
                return false;
            }

            if (sizeProperty && fromValue > 0) {
                if (fromProperty == CHART_WIDTH_IN_PIXELS) {
                    savedWidth = fromValue;
                } else {
                    savedHeight = fromValue;
                }
            }
        }

        if (integerCount < ArraySize(integerKeys) && isValidInteger(fromProperty, fromValue)) {
            integerKeys[integerCount] = fromProperty;
            integerValues[integerCount] = fromValue;
            integerCount++;
        }

        return true;
    }

    /**
     * 価格軸の上下限と右余白の割合を共有する。
     */
    static bool getDouble(const long fromChart, const ENUM_CHART_PROPERTY_DOUBLE fromProperty,
            const int fromWindow, double &fromValue) {
        if (!isTarget(fromChart, fromWindow)) {
            return DrawSyncTiming::chartDouble(fromChart, fromProperty, fromWindow, fromValue);
        }

        for (int i = 0; i < doubleCount; i++) {
            if (doubleKeys[i] == fromProperty) {
                fromValue = doubleValues[i];

                return true;
            }
        }

        if (!DrawSyncTiming::chartDouble(fromChart, fromProperty, fromWindow, fromValue)) {
            return false;
        }

        if (doubleCount < ArraySize(doubleKeys) && MathIsValidNumber(fromValue)
                && (fromProperty == CHART_PRICE_MIN || fromProperty == CHART_PRICE_MAX
                    || fromProperty == CHART_SHIFT_SIZE)) {
            doubleKeys[doubleCount] = fromProperty;
            doubleValues[doubleCount] = fromValue;
            doubleCount++;
        }

        return true;
    }

    /**
     * 取得失敗時に0を返す形式で価格範囲を参照する。
     */
    static double getDouble(const long fromChart, const ENUM_CHART_PROPERTY_DOUBLE fromProperty,
            const int fromWindow) {
        double value = 0.0;
        if (!getDouble(fromChart, fromProperty, fromWindow, value)) {
            return 0.0;
        }

        return value;
    }

    /**
     * 自チャートの最新足だけを共有する。過去足や他の時間足は毎回参照する。
     */
    static datetime barTime(const string fromSymbol, const ENUM_TIMEFRAMES fromPeriod, const int fromShift) {
        if (depth == 0 || fromShift != 0 || fromPeriod != _Period || fromSymbol != _Symbol) {
            return iTime(fromSymbol, fromPeriod, fromShift);
        }

        if (latest <= 0) {
            latest = iTime(fromSymbol, fromPeriod, fromShift);
        }

        return latest;
    }

    /**
     * 自チャートの履歴本数を共有する。履歴準備中の0件は次の参照で取り直す。
     */
    static int barCount(const string fromSymbol, const ENUM_TIMEFRAMES fromPeriod) {
        if (depth == 0 || fromPeriod != _Period || fromSymbol != _Symbol) {
            return Bars(fromSymbol, fromPeriod);
        }

        if (count <= 0) {
            count = Bars(fromSymbol, fromPeriod);
        }

        return count;
    }

private:
    /** このスコープが描画中ならtrue。 */
    bool active;

    /** 同じインジケーター内の描画の深さ。 */
    static int depth;

    /** 画面変更または上下FITによる無効化の通し番号。 */
    static long viewRevision;

    /** 通常チャートで画面サイズを再利用する場合true。 */
    static bool reuseSize;

    /** 実寸の確認を開始した時刻（ミリ秒）。 */
    static ulong sizeTick;

    /** 確認済みのメイン窓の幅。 */
    static long savedWidth;

    /** 確認済みのメイン窓の高さ。 */
    static long savedHeight;

    /** 取得済みの整数項目数。 */
    static int integerCount;

    /** 表示サイズ・可視範囲・縮尺・右余白の設定。 */
    static ENUM_CHART_PROPERTY_INTEGER integerKeys[8];

    /** 整数項目と同じ添字の取得値。 */
    static long integerValues[8];

    /** 取得済みの小数項目数。 */
    static int doubleCount;

    /** 価格軸の上下限と右余白の割合。 */
    static ENUM_CHART_PROPERTY_DOUBLE doubleKeys[3];

    /** 小数項目と同じ添字の取得値。 */
    static double doubleValues[3];

    /** 最新足時刻。 */
    static datetime latest;

    /** 自チャートの履歴本数。 */
    static int count;

    /**
     * 描画中の自チャートのメイン窓だけを対象にする。
     */
    static bool isTarget(const long fromChart, const int fromWindow) {
        return depth > 0 && fromWindow == 0 && (fromChart == 0 || fromChart == ChartID());
    }

    /**
     * サイズ未確定・表示位置未確定の値を次の参照まで残さない。
     */
    static bool isValidInteger(const ENUM_CHART_PROPERTY_INTEGER fromProperty, const long fromValue) {
        if (fromProperty == CHART_WIDTH_IN_PIXELS || fromProperty == CHART_HEIGHT_IN_PIXELS
                || fromProperty == CHART_VISIBLE_BARS) {
            return fromValue > 0;
        }

        if (fromProperty == CHART_FIRST_VISIBLE_BAR) {
            return fromValue >= 0;
        }

        return fromProperty == CHART_SCALE || fromProperty == CHART_SHIFT
            || fromProperty == CHART_SCALEFIX_11 || fromProperty == CHART_SCALE_PT_PER_BAR;
    }
};

int DrawChartViewCache::depth = 0;
long DrawChartViewCache::viewRevision = 0;
bool DrawChartViewCache::reuseSize = false;
ulong DrawChartViewCache::sizeTick = 0;
long DrawChartViewCache::savedWidth = 0;
long DrawChartViewCache::savedHeight = 0;
int DrawChartViewCache::integerCount = 0;
ENUM_CHART_PROPERTY_INTEGER DrawChartViewCache::integerKeys[8];
long DrawChartViewCache::integerValues[8];
int DrawChartViewCache::doubleCount = 0;
ENUM_CHART_PROPERTY_DOUBLE DrawChartViewCache::doubleKeys[3];
double DrawChartViewCache::doubleValues[3];
datetime DrawChartViewCache::latest = 0;
int DrawChartViewCache::count = 0;

#endif // MSTNG_DRAW_CHART_VIEW_CACHE_MQH
