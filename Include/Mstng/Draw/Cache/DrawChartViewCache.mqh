//+------------------------------------------------------------------+
//|                                           DrawChartViewCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_VIEW_CACHE_MQH
#define MSTNG_DRAW_CHART_VIEW_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>

/**
 * 自チャートのメイン窓で取得した情報を描画中に共有する。通常版ではサイズ・縮尺・右余白設定と短時間の可視範囲を引き継ぐ。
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
            retainSettings();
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
     * 画面変更通知を受け取る通常チャートだけでイベントをまたいで表示設定を共有する。
     */
    static void setSizeReuse(const bool fromEnabled) {
        reuseSize = fromEnabled;
        seriesTime = 0;
        seriesCount = 0;
        invalidate();
    }

    /**
     * 通常版のOnCalculateで新規足と履歴の再取得を検出し、表示範囲の引き継ぎを止める。
     */
    static void observeSeries(const datetime fromBar, const int fromCount, const int fromPrevious) {
        if (!reuseSize) {
            return;
        }

        if (fromPrevious <= 0 || fromBar <= 0 || fromCount <= 0 || seriesTime != fromBar || seriesCount != fromCount) {
            invalidate();
            seriesTime = fromBar;
            seriesCount = fromCount;
        }
    }

    /**
     * 画面変更時と上下FITで表示条件を書き換える直前に無効化する。時系列は引き続き使用できる。
     */
    static void invalidate() {
        viewRevision++;
        rangeCount = 0;
        rangeRetained = false;
        integerCount = 0;
        doubleCount = 0;
        if (reuseSize) {
            sizeTick = GetTickCount64();
        }
    }

    /**
     * 通常固定のまま上下限だけを書き換えた場合、同一描画内の横位置とサイズを保持する。
     * 価格座標は無効にし、画面設定の有効期限は延長しない。
     */
    static void invalidatePriceRange() {
        viewRevision++;
        retainShiftSize();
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
                if (rangeRetained && (fromProperty == CHART_FIRST_VISIBLE_BAR || fromProperty == CHART_VISIBLE_BARS)) {
                    DrawSyncTiming::recordRangeHit();
                    rangeRetained = false;
                }

                fromValue = integerValues[i];

                return true;
            }
        }

        if (!DrawSyncTiming::chartInteger(fromChart, fromProperty, fromWindow, fromValue)) {
            return false;
        }

        if (integerCount < ArraySize(integerKeys) && isValidInteger(fromProperty, fromValue)) {
            if (reuseSize && (fromProperty == CHART_FIRST_VISIBLE_BAR || fromProperty == CHART_VISIBLE_BARS)) {
                if (rangeCount == 0) {
                    rangeTick = GetTickCount64();
                }

                rangeCount++;
            }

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

    /** 通常チャートで表示設定を再利用する場合true。 */
    static bool reuseSize;

    /** 表示設定の確認を開始した時刻（ミリ秒）。 */
    static ulong sizeTick;

    /** 通常版が最後に受け取った現在足時刻。 */
    static datetime seriesTime;

    /** 通常版が最後に受け取った履歴本数。 */
    static int seriesCount;

    /** 先頭足と可視本数の取得を開始した時刻（ミリ秒）。 */
    static ulong rangeTick;

    /** 同じイベントで取得できた可視範囲の項目数。 */
    static int rangeCount;

    /** 前回から引き継いだ可視範囲をまだ参照していない場合true。 */
    static bool rangeRetained;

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
     * 可視範囲は先頭足と本数が揃った場合だけ1.5秒間引き継ぐ。価格軸は毎回、表示設定は最長5秒で取り直す。
     */
    static void retainSettings() {
        rangeRetained = false;
        if (!reuseSize) {
            integerCount = 0;
            doubleCount = 0;

            return;
        }

        ulong now = GetTickCount64();
        if ((integerCount == 0 && doubleCount == 0) || now < sizeTick || now - sizeTick >= 5000) {
            integerCount = 0;
            doubleCount = 0;
            rangeCount = 0;
            sizeTick = now;

            return;
        }

        if (rangeCount == 2 && seriesTime > 0 && seriesCount > 0 && now >= rangeTick && now - rangeTick < 1500) {
            rangeRetained = true;
            retainShiftSize();

            return;
        }

        rangeCount = 0;
        int kept = 0;
        for (int i = 0; i < integerCount; i++) {
            if (integerKeys[i] == CHART_FIRST_VISIBLE_BAR || integerKeys[i] == CHART_VISIBLE_BARS) {
                continue;
            }

            integerKeys[kept] = integerKeys[i];
            integerValues[kept] = integerValues[i];
            kept++;
        }

        integerCount = kept;
        retainShiftSize();
    }

    /**
     * 実数項目のうち、価格上下限に依存しない右余白だけを残す。
     */
    static void retainShiftSize() {
        int kept = 0;
        for (int i = 0; i < doubleCount; i++) {
            if (doubleKeys[i] == CHART_SHIFT_SIZE) {
                doubleKeys[kept] = doubleKeys[i];
                doubleValues[kept] = doubleValues[i];
                kept++;
            }
        }

        doubleCount = kept;
    }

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
datetime DrawChartViewCache::seriesTime = 0;
int DrawChartViewCache::seriesCount = 0;
ulong DrawChartViewCache::rangeTick = 0;
int DrawChartViewCache::rangeCount = 0;
bool DrawChartViewCache::rangeRetained = false;
int DrawChartViewCache::integerCount = 0;
ENUM_CHART_PROPERTY_INTEGER DrawChartViewCache::integerKeys[8];
long DrawChartViewCache::integerValues[8];
int DrawChartViewCache::doubleCount = 0;
ENUM_CHART_PROPERTY_DOUBLE DrawChartViewCache::doubleKeys[3];
double DrawChartViewCache::doubleValues[3];
datetime DrawChartViewCache::latest = 0;
int DrawChartViewCache::count = 0;

#endif // MSTNG_DRAW_CHART_VIEW_CACHE_MQH
