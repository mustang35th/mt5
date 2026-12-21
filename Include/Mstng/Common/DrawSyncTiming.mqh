//+------------------------------------------------------------------+
//|                                               DrawSyncTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_SYNC_TIMING_MQH
#define MSTNG_DRAW_SYNC_TIMING_MQH

/**
 * 通常版の描画中に同期取得したAPIの回数と経過時間をインスタンス単位で集計する。
 * 呼出元が遅延診断を有効にした場合だけ時計を読む。待機と実処理は区別しない。
 */
class DrawSyncTiming {
public:
    /**
     * 初期化・終了時に前回の記録を破棄する。
     */
    static void reset(const bool fromEnabled) {
        enabled = fromEnabled;
        ArrayInitialize(calls, 0);
        ArrayInitialize(totalUs, 0);
        ArrayInitialize(maxUs, 0);
        started = 0;
    }

    /**
     * 記録のあるAPIだけを遅延ログの出力周期に合わせて返す。
     */
    static string takeLog(const ulong fromNow) {
        if (!enabled || started == 0) {
            return "";
        }

        ulong duration = 0;
        if (fromNow >= started) {
            duration = (fromNow - started) / 1000;
        }

        string names[7] = {"ObjectFind", "ObjectGetInteger", "ObjectGetString", "ChartGetInteger",
            "ChartGetDouble", "CopyRates", "iBarShift"};
        string message = StringFormat("DRAW_SYNC windowMs=%I64u", duration);
        for (int i = 0; i < ArraySize(names); i++) {
            if (calls[i] > 0) {
                message += StringFormat(" %s(count=%I64u totalUs=%I64u maxUs=%I64u)",
                    names[i], calls[i], totalUs[i], maxUs[i]);
            }
        }

        reset(true);

        return message;
    }

    /**
     * オブジェクトの検索を計測する。
     */
    static int findObject(const long fromChart, const string fromName) {
        ulong before = begin();
        int result = ObjectFind(fromChart, fromName);
        record(0, before);

        return result;
    }

    /**
     * 整数プロパティの取得を計測する。
     */
    static long objectInteger(const long fromChart, const string fromName,
            const ENUM_OBJECT_PROPERTY_INTEGER fromProperty) {
        ulong before = begin();
        long result = ObjectGetInteger(fromChart, fromName, fromProperty);
        record(1, before);

        return result;
    }

    /**
     * 成否と値を別々に受け取る整数プロパティの取得を計測する。
     */
    static bool objectInteger(const long fromChart, const string fromName,
            const ENUM_OBJECT_PROPERTY_INTEGER fromProperty, const int fromModifier, long &toValue) {
        ulong before = begin();
        bool result = ObjectGetInteger(fromChart, fromName, fromProperty, fromModifier, toValue);
        record(1, before);

        return result;
    }

    /**
     * 文字列プロパティの取得を計測する。
     */
    static string objectString(const long fromChart, const string fromName,
            const ENUM_OBJECT_PROPERTY_STRING fromProperty) {
        ulong before = begin();
        string result = ObjectGetString(fromChart, fromName, fromProperty);
        record(2, before);

        return result;
    }

    /**
     * チャート整数値の取得を計測する。
     */
    static bool chartInteger(const long fromChart, const ENUM_CHART_PROPERTY_INTEGER fromProperty,
            const int fromWindow, long &toValue) {
        ulong before = begin();
        bool result = ChartGetInteger(fromChart, fromProperty, fromWindow, toValue);
        record(3, before);

        return result;
    }

    /**
     * チャート実数値の取得を計測する。
     */
    static bool chartDouble(const long fromChart, const ENUM_CHART_PROPERTY_DOUBLE fromProperty,
            const int fromWindow, double &toValue) {
        ulong before = begin();
        bool result = ChartGetDouble(fromChart, fromProperty, fromWindow, toValue);
        record(4, before);

        return result;
    }

    /**
     * 価格系列の取得を計測する。
     */
    static int copyRates(const string fromSymbol, const ENUM_TIMEFRAMES fromFrame, const int fromStart,
            const int fromCount, MqlRates &toRates[]) {
        ulong before = begin();
        int result = CopyRates(fromSymbol, fromFrame, fromStart, fromCount, toRates);
        record(5, before);

        return result;
    }

    /**
     * 時刻からの足位置取得を計測する。
     */
    static int barShift(const string fromSymbol, const ENUM_TIMEFRAMES fromFrame,
            const datetime fromTime, const bool fromExact) {
        ulong before = begin();
        int result = iBarShift(fromSymbol, fromFrame, fromTime, fromExact);
        record(6, before);

        return result;
    }

private:
    /** 通常版の遅延診断が有効な場合true。 */
    static bool enabled;

    /** 集計対象の最初の取得開始時刻。 */
    static ulong started;

    /** API別の実行回数。 */
    static ulong calls[7];

    /** API別の累積時間（マイクロ秒）。 */
    static ulong totalUs[7];

    /** API別の最大時間（マイクロ秒）。 */
    static ulong maxUs[7];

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
        if (now < fromBefore) {
            return;
        }

        if (started == 0) {
            started = fromBefore;
        }

        ulong elapsed = now - fromBefore;
        calls[fromIndex]++;
        totalUs[fromIndex] += elapsed;
        if (elapsed > maxUs[fromIndex]) {
            maxUs[fromIndex] = elapsed;
        }
    }
};

bool DrawSyncTiming::enabled = false;
ulong DrawSyncTiming::started = 0;
ulong DrawSyncTiming::calls[7];
ulong DrawSyncTiming::totalUs[7];
ulong DrawSyncTiming::maxUs[7];

#endif // MSTNG_DRAW_SYNC_TIMING_MQH
