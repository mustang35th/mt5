//+------------------------------------------------------------------+
//|                                               DrawSyncTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_SYNC_TIMING_MQH
#define MSTNG_DRAW_SYNC_TIMING_MQH

/** 同期取得のAPI別集計の添字。 */
enum DrawSyncApi {
    syncFindObject,
    syncObjectInteger,
    syncObjectString,
    syncChartInteger,
    syncChartDouble,
    syncCopyRates,
    syncBarShift,
    syncProject,
    syncInverse,
    syncApiCount
};

/** API別集計に続けて格納する呼出元別集計の添字。 */
enum DrawSyncOwner {
    syncOther = syncApiCount,
    syncPanel,
    syncStatistics,
    syncMarkers,
    syncWave,
    syncFit,
    syncAlerts,
    syncAxis,
    syncChangePrepare,
    syncChangeWave,
    syncChangeLayers,
    syncMetricCount
};

/**
 * 同期取得1項目分の回数と経過時間（マイクロ秒）。
 */
struct DrawSyncSample {
    /** 呼出回数。 */
    ulong calls;

    /** 合計時間。 */
    ulong totalUs;

    /** 最大時間。 */
    ulong maxUs;
};

/**
 * 通常版の描画中に同期取得したAPIの回数と経過時間をインスタンス単位で集計する。
 * 呼出元が遅延診断を有効にした場合だけ時計を読む。待機と実処理は区別しない。
 */
class DrawSyncTiming {
public:
    /**
     * 入れ子の描画から復帰できるよう、変更前の呼出元を返す。
     */
    static DrawSyncOwner selectOwner(const DrawSyncOwner fromOwner) {
        DrawSyncOwner previous = owner;
        owner = fromOwner;

        return previous;
    }

    /**
     * 初期化・終了時に前回の記録を破棄する。
     */
    static void reset(const bool fromEnabled) {
        enabled = fromEnabled;
        for (int i = 0; i < syncMetricCount; i++) {
            samples[i].calls = 0;
            samples[i].totalUs = 0;
            samples[i].maxUs = 0;
        }

        started = 0;
        pendingWrites = 0;
        peakWrites = 0;
        peakSyncUs = 0;
        peakApi = 0;
    }

    /**
     * 記録のあるAPI・呼出元だけを遅延ログの出力周期に合わせて返す。
     */
    static string takeLog(const ulong fromNow) {
        if (!enabled || started == 0) {
            return "";
        }

        ulong duration = 0;
        if (fromNow >= started) {
            duration = (fromNow - started) / 1000;
        }

        string names[syncMetricCount] = {"ObjectFind", "ObjectGetInteger", "ObjectGetString", "ChartGetInteger",
            "ChartGetDouble", "CopyRates", "iBarShift", "ChartTimePriceToXY", "ChartXYToTimePrice",
            "Other", "Panel", "Statistics", "Markers",
            "Wave", "Fit", "Alerts", "Axis", "ChangePrepare", "ChangeWave", "ChangeLayers"};
        string message = StringFormat("DRAW_SYNC windowMs=%I64u", duration);
        for (int i = 0; i < ArraySize(names); i++) {
            if (samples[i].calls > 0) {
                message += StringFormat(" %s(count=%I64u totalUs=%I64u maxUs=%I64u)",
                    names[i], samples[i].calls, samples[i].totalUs, samples[i].maxUs);
            }
        }

        if (peakSyncUs > 0) {
            message += StringFormat(" SyncPeak(api=%s us=%I64u trackedWrites=%I64u)", names[peakApi], peakSyncUs, peakWrites);
        }

        reset(true);

        return message;
    }

    /**
     * 前回の計測対象API以降に描画キャッシュと上下FITが発行できた命令を数える。
     * MT5内部の未処理件数ではない。元の成否をそのまま呼出側へ返す。
     */
    static bool command(const bool fromSuccess) {
        if (enabled && fromSuccess) {
            pendingWrites++;
        }

        return fromSuccess;
    }

    /**
     * 表示変更の区間を開始し、次の区間までの起点を返す。
     */
    static ulong startPhase() {
        return begin();
    }

    /**
     * 画面変更の各区間を同期API別の集計と独立して記録する。
     */
    static void markPhase(const DrawSyncOwner fromPhase, ulong &fromStarted) {
        if (!enabled) {
            return;
        }

        ulong now = GetMicrosecondCount();
        if (now >= fromStarted) {
            if (started == 0) {
                started = fromStarted;
            }

            addSample(fromPhase, now - fromStarted);
        }

        fromStarted = now;
    }

    /**
     * 時刻・価格から画面座標への変換を計測する。
     */
    static bool project(const long fromChart, const int fromWindow, const datetime fromTime,
            const double fromPrice, int &toX, int &toY) {
        ulong before = begin();
        bool result = ChartTimePriceToXY(fromChart, fromWindow, fromTime, fromPrice, toX, toY);
        record(syncProject, before);

        return result;
    }

    /**
     * 画面座標から時刻・価格への変換を計測する。
     */
    static bool inverse(const long fromChart, const int fromX, const int fromY,
            int &toWindow, datetime &toTime, double &toPrice) {
        ulong before = begin();
        bool result = ChartXYToTimePrice(fromChart, fromX, fromY, toWindow, toTime, toPrice);
        record(syncInverse, before);

        return result;
    }

    /**
     * オブジェクトの検索を計測する。
     */
    static int findObject(const long fromChart, const string fromName) {
        ulong before = begin();
        int result = ObjectFind(fromChart, fromName);
        record(syncFindObject, before);

        return result;
    }

    /**
     * 整数プロパティの取得を計測する。
     */
    static long objectInteger(const long fromChart, const string fromName,
            const ENUM_OBJECT_PROPERTY_INTEGER fromProperty) {
        ulong before = begin();
        long result = ObjectGetInteger(fromChart, fromName, fromProperty);
        record(syncObjectInteger, before);

        return result;
    }

    /**
     * 成否と値を別々に受け取る整数プロパティの取得を計測する。
     */
    static bool objectInteger(const long fromChart, const string fromName,
            const ENUM_OBJECT_PROPERTY_INTEGER fromProperty, const int fromModifier, long &toValue) {
        ulong before = begin();
        bool result = ObjectGetInteger(fromChart, fromName, fromProperty, fromModifier, toValue);
        record(syncObjectInteger, before);

        return result;
    }

    /**
     * 文字列プロパティの取得を計測する。
     */
    static string objectString(const long fromChart, const string fromName,
            const ENUM_OBJECT_PROPERTY_STRING fromProperty) {
        ulong before = begin();
        string result = ObjectGetString(fromChart, fromName, fromProperty);
        record(syncObjectString, before);

        return result;
    }

    /**
     * チャート整数値の取得を計測する。
     */
    static bool chartInteger(const long fromChart, const ENUM_CHART_PROPERTY_INTEGER fromProperty,
            const int fromWindow, long &toValue) {
        ulong before = begin();
        bool result = ChartGetInteger(fromChart, fromProperty, fromWindow, toValue);
        record(syncChartInteger, before);

        return result;
    }

    /**
     * チャート実数値の取得を計測する。
     */
    static bool chartDouble(const long fromChart, const ENUM_CHART_PROPERTY_DOUBLE fromProperty,
            const int fromWindow, double &toValue) {
        ulong before = begin();
        bool result = ChartGetDouble(fromChart, fromProperty, fromWindow, toValue);
        record(syncChartDouble, before);

        return result;
    }

    /**
     * 価格系列の取得を計測する。
     */
    static int copyRates(const string fromSymbol, const ENUM_TIMEFRAMES fromFrame, const int fromStart,
            const int fromCount, MqlRates &toRates[]) {
        ulong before = begin();
        int result = CopyRates(fromSymbol, fromFrame, fromStart, fromCount, toRates);
        record(syncCopyRates, before);

        return result;
    }

    /**
     * 時刻からの足位置取得を計測する。
     */
    static int barShift(const string fromSymbol, const ENUM_TIMEFRAMES fromFrame,
            const datetime fromTime, const bool fromExact) {
        ulong before = begin();
        int result = iBarShift(fromSymbol, fromFrame, fromTime, fromExact);
        record(syncBarShift, before);

        return result;
    }

private:
    /** 通常版の遅延診断が有効な場合true。 */
    static bool enabled;

    /** 集計対象の最初の取得開始時刻。 */
    static ulong started;

    /** 前回の同期取得以降の計測対象描画命令数。 */
    static ulong pendingWrites;

    /** 最長の同期取得直前の描画命令数。 */
    static ulong peakWrites;

    /** 最長の同期取得時間。 */
    static ulong peakSyncUs;

    /** 最長時間を記録したAPI。 */
    static int peakApi;

    /** 現在の描画処理。 */
    static DrawSyncOwner owner;

    /** API別・呼出元別の計測結果。 */
    static DrawSyncSample samples[syncMetricCount];

    /**
     * 計測対象外では時計の取得を省略する。
     */
    static ulong begin() {
        if (!enabled) {
            return 0;
        }

        return GetMicrosecondCount();
    }

    /**
     * 巻戻し時の不正な経過時間を除いて加算する。
     */
    static void record(const int fromIndex, const ulong fromBefore) {
        if (!enabled) {
            return;
        }

        ulong now = GetMicrosecondCount();
        ulong writes = pendingWrites;
        pendingWrites = 0;
        if (now < fromBefore) {
            return;
        }

        if (started == 0) {
            started = fromBefore;
        }

        if (now - fromBefore > peakSyncUs) {
            peakSyncUs = now - fromBefore;
            peakWrites = writes;
            peakApi = fromIndex;
        }

        addSample(fromIndex, now - fromBefore);
        addSample(owner, now - fromBefore);
    }

    /**
     * 同じ計測値をAPIと最も内側の呼出元に一度ずつ加算する。
     */
    static void addSample(const int fromIndex, const ulong elapsed) {
        samples[fromIndex].calls++;
        samples[fromIndex].totalUs += elapsed;
        if (elapsed > samples[fromIndex].maxUs) {
            samples[fromIndex].maxUs = elapsed;
        }
    }
};

bool DrawSyncTiming::enabled = false;
ulong DrawSyncTiming::started = 0;
ulong DrawSyncTiming::pendingWrites = 0;
ulong DrawSyncTiming::peakWrites = 0;
ulong DrawSyncTiming::peakSyncUs = 0;
int DrawSyncTiming::peakApi = 0;
DrawSyncOwner DrawSyncTiming::owner = syncOther;
DrawSyncSample DrawSyncTiming::samples[syncMetricCount];

/**
 * 早期終了を含め、描画処理の終了時に呼出元を戻す。
 */
class DrawSyncScope {
public:
    /**
     * この区間の同期取得先を切り替える。
     */
    DrawSyncScope(const DrawSyncOwner fromOwner) {
        this.previous = DrawSyncTiming::selectOwner(fromOwner);
    }

    /**
     * 外側の描画区間へ戻す。
     */
    ~DrawSyncScope() {
        DrawSyncTiming::selectOwner(this.previous);
    }

private:
    /** 外側の描画処理。 */
    DrawSyncOwner previous;
};

#endif // MSTNG_DRAW_SYNC_TIMING_MQH
