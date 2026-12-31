//+------------------------------------------------------------------+
//|                                           DrawChartViewCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_VIEW_CACHE_MQH
#define MSTNG_DRAW_CHART_VIEW_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawVisibleRangeCache.mqh>

/** 幅・高さと背面の固定モードの再取得間隔（ミリ秒）。 */
const ulong drawViewDimensionsMs = 30000;

/** 通常の表示設定の再取得間隔（ミリ秒）。 */
const ulong drawViewSettingsMs = 5000;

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
            projectionRevision++;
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
        visibleRange.reset();
        invalidate();
    }

    /**
     * 通常版のOnCalculateで新規足と履歴の再取得を検出し、表示範囲の引き継ぎを止める。
     */
    static void observeSeries(const datetime fromBar, const int fromCount, const int fromPrevious) {
        if (reuseSize && visibleRange.observeSeries(fromBar, fromCount, fromPrevious)) {
            invalidate();
        }
    }

    /**
     * 画面変更時と上下FITで表示条件を書き換える直前に無効化する。時系列は引き続き使用できる。
     */
    static void invalidate() {
        projectionRevision++;
        viewRevision++;
        rangeRevision++;
        visibleRange.clear();
        integerCount = 0;
        doubleCount = 0;
        if (reuseSize) {
            sizeTick = GetTickCount64();
            dimensionTick = sizeTick;
        }
    }

    /**
     * 通常固定のまま上下限だけを書き換えた場合、同一描画内の横位置とサイズを保持する。
     * 価格座標は無効にし、画面設定の有効期限は延長しない。
     */
    static void invalidatePriceRange() {
        projectionRevision++;
        viewRevision++;
        retainShiftSize();
    }

    /**
     * 価格の上下限が無効な組だった場合、同じ投影条件で1回だけ両方を取り直す。
     * 描画区間外や別チャートでは価格を共有していないため、呼出側の1回制限だけを使う。
     */
    static bool beginPriceRetry(const long fromChart) {
        if (!isTarget(fromChart, 0)) {
            return true;
        }

        if (priceRetryRevision == projectionRevision) {
            return false;
        }

        priceRetryRevision = projectionRevision;
        retainShiftSize();

        return true;
    }

    /**
     * 同一描画区間の主チャートで表示条件を共有できる間だけ有効な番号を返す。
     * 上下FITによる価格範囲変更と系列・表示範囲の破棄でも更新する。
     */
    static long getProjectionRevision(const long fromChart) {
        if (!isTarget(fromChart, 0)) {
            return 0;
        }

        return projectionRevision;
    }

    /**
     * 画面変更通知と上下FITによる表示条件の変更を識別する。
     */
    static long getViewRevision() {
        return viewRevision;
    }

    /**
     * 表示足範囲の変更を判別する。上下FITだけの変更では進めない。
     */
    static long getRangeRevision() {
        return rangeRevision;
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

        if (fromProperty == CHART_FIRST_VISIBLE_BAR || fromProperty == CHART_VISIBLE_BARS) {
            return visibleRange.read(fromChart, fromProperty, reuseSize, fromValue);
        }

        for (int i = 0; i < integerCount; i++) {
            if (integerKeys[i] == fromProperty) {
                fromValue = integerValues[i];

                return true;
            }
        }

        if (!DrawSyncTiming::chartInteger(fromChart, fromProperty, fromWindow, fromValue)) {
            return false;
        }

        if (integerCount < ArraySize(integerKeys) && isValidInteger(fromProperty, fromValue)) {
            integerKeys[integerCount] = fromProperty;
            integerValues[integerCount] = fromValue;
            integerCount++;
        }

        return true;
    }

    /**
     * 価格軸の上下限・固定範囲と右余白の割合を共有する。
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
                    || fromProperty == CHART_FIXED_MIN || fromProperty == CHART_FIXED_MAX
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

    /** 表示条件の読込結果を共有できる描画区間の番号。 */
    static long projectionRevision;

    /** 無効な価格の上下限を再取得した投影条件の番号。 */
    static long priceRetryRevision;

    /** 画面変更または上下FITによる無効化の通し番号。 */
    static long viewRevision;

    /** チャートの表示範囲または価格履歴の無効化番号。 */
    static long rangeRevision;

    /** 通常チャートで表示設定を再利用する場合true。 */
    static bool reuseSize;

    /** 背面から前面へ戻る最初の描画では表示条件を取り直す。 */
    static bool lastBackground;

    /** 表示設定の確認を開始した時刻（ミリ秒）。 */
    static ulong sizeTick;

    /** 幅・高さの有効期間の基準時刻。設定の再取得では延長しない。 */
    static ulong dimensionTick;

    /** メイン窓の可視範囲と時系列の有効性。 */
    static DrawVisibleRangeCache visibleRange;

    /** 取得済みの整数項目数。 */
    static int integerCount;

    /** 表示サイズ・縮尺・右余白の設定。 */
    static ENUM_CHART_PROPERTY_INTEGER integerKeys[7];

    /** 整数項目と同じ添字の取得値。 */
    static long integerValues[7];

    /** 取得済みの小数項目数。 */
    static int doubleCount;

    /** 価格軸の上下限と右余白の割合。 */
    static ENUM_CHART_PROPERTY_DOUBLE doubleKeys[5];

    /** 小数項目と同じ添字の取得値。 */
    static double doubleValues[5];

    /** 最新足時刻。 */
    static datetime latest;

    /** 自チャートの履歴本数。 */
    static int count;

    /**
     * 幅・高さと背面の縮尺・余白・固定モードは最長30秒、その他の設定は最長5秒だけ引き継ぐ。
     */
    static void retainSettings() {
        if (!reuseSize) {
            integerCount = 0;
            doubleCount = 0;
            visibleRange.clear();

            return;
        }

        bool background = DrawChartActivity::isBackground();
        if (lastBackground && !background) {
            invalidate();
        }

        lastBackground = background;
        ulong now = GetTickCount64();
        bool refreshDimensions = now < sizeTick || now < dimensionTick || now - dimensionTick >= drawViewDimensionsMs;
        if ((integerCount == 0 && doubleCount == 0 && visibleRange.isEmpty())
                || refreshDimensions || now - sizeTick >= drawViewSettingsMs) {
            if (refreshDimensions) {
                integerCount = 0;
                dimensionTick = now;
            } else {
                retainDimensions(background);
            }

            if (background && !refreshDimensions) {
                retainShiftSize();
            } else {
                doubleCount = 0;
            }

            // サイズ更新の直前に取得した表示範囲は、固有の期限まで利用する。
            if (now < sizeTick) {
                visibleRange.clear();
            } else {
                visibleRange.retain(now);
            }

            sizeTick = now;

            return;
        }

        visibleRange.retain(now);
        retainShiftSize();
    }

    /**
     * 背面の縮尺・余白・固定モードは幅・高さと同じ期限で保持し、途中の参照で期限を延長しない。
     */
    static void retainDimensions(const bool fromBackground) {
        int kept = 0;
        for (int i = 0; i < integerCount; i++) {
            bool fixedMode = fromBackground && isFixedMode(integerKeys[i]);
            if (fixedMode) {
                DrawWorkload::recordCheck(fitModeReuse);
            }

            bool layout = fromBackground && (integerKeys[i] == CHART_SCALE || integerKeys[i] == CHART_SHIFT);
            if (fixedMode || isDimension(integerKeys[i]) || layout) {
                integerKeys[kept] = integerKeys[i];
                integerValues[kept] = integerValues[i];
                kept++;
            }
        }

        integerCount = kept;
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
     * サイズ未確定の値を次の参照まで残さない。
     */
    static bool isValidInteger(const ENUM_CHART_PROPERTY_INTEGER fromProperty, const long fromValue) {
        if (isDimension(fromProperty)) {
            return fromValue > 0;
        }

        return fromProperty == CHART_SCALE || fromProperty == CHART_SHIFT || isFixedMode(fromProperty);
    }

    /**
     * 表示領域の幅・高さに該当するかを返す。
     */
    static bool isDimension(const ENUM_CHART_PROPERTY_INTEGER fromProperty) {
        return fromProperty == CHART_WIDTH_IN_PIXELS || fromProperty == CHART_HEIGHT_IN_PIXELS;
    }

    /**
     * 上下FITが参照する価格軸の固定モードに該当するかを返す。
     */
    static bool isFixedMode(const ENUM_CHART_PROPERTY_INTEGER fromProperty) {
        return fromProperty == CHART_SCALEFIX || fromProperty == CHART_SCALEFIX_11 || fromProperty == CHART_SCALE_PT_PER_BAR;
    }
};

int DrawChartViewCache::depth = 0;
long DrawChartViewCache::projectionRevision = 0;
long DrawChartViewCache::priceRetryRevision = 0;
long DrawChartViewCache::viewRevision = 0;
long DrawChartViewCache::rangeRevision = 0;
bool DrawChartViewCache::reuseSize = false;
bool DrawChartViewCache::lastBackground = false;
ulong DrawChartViewCache::sizeTick = 0;
ulong DrawChartViewCache::dimensionTick = 0;
DrawVisibleRangeCache DrawChartViewCache::visibleRange;
int DrawChartViewCache::integerCount = 0;
ENUM_CHART_PROPERTY_INTEGER DrawChartViewCache::integerKeys[7];
long DrawChartViewCache::integerValues[7];
int DrawChartViewCache::doubleCount = 0;
ENUM_CHART_PROPERTY_DOUBLE DrawChartViewCache::doubleKeys[5];
double DrawChartViewCache::doubleValues[5];
datetime DrawChartViewCache::latest = 0;
int DrawChartViewCache::count = 0;

#endif // MSTNG_DRAW_CHART_VIEW_CACHE_MQH
