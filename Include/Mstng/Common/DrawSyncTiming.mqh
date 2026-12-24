//+------------------------------------------------------------------+
//|                                               DrawSyncTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_SYNC_TIMING_MQH
#define MSTNG_DRAW_SYNC_TIMING_MQH

#include <Mstng\Common\DrawSyncLogFormatter.mqh>
#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Common\DrawSyncStatistics.mqh>

/**
 * 同期取得の単発遅延と、通常タイマー内の累積待ち時間を判定する。
 */
class DrawSyncBudget {
public:
    /**
     * 過去の遅延とタイマーの集計を破棄する。
     */
    void reset() {
        this.slowReadStarted = 0;
        this.setActive(false);
    }

    /**
     * タイマー更新の開始・終了時に累積待ち時間を区切る。
     */
    void setActive(const bool fromActive) {
        this.active = fromActive;
        this.waitUs = 0;
    }

    /**
     * 指定時刻以降に延期判定の対象となる同期取得があったか。
     */
    bool hasSlowReadSince(const ulong fromStarted) const {
        return this.slowReadStarted > 0 && this.slowReadStarted >= fromStarted;
    }

    /**
     * 単発の遅延は常に記録し、累積で初めて閾値を超えた場合だけtrueを返す。
     */
    bool observe(const ulong fromBefore, const ulong fromNow) {
        if (fromNow < fromBefore) {
            return false;
        }

        ulong elapsed = fromNow - fromBefore;
        bool cumulative = false;
        if (!DrawSyncPolicy::isSlow(elapsed)) {
            if (!this.active) {
                return false;
            }

            this.waitUs += elapsed;
            if (!DrawSyncPolicy::isSlow(this.waitUs)) {
                return false;
            }

            cumulative = true;
        }

        this.slowReadStarted = fromBefore;
        this.active = false;

        return cumulative;
    }

private:
    /** タイマー内の同期取得を集計中か。 */
    bool active;

    /** 今回のタイマー内での累積待ち時間。 */
    ulong waitUs;

    /** 直近の遅延判定に該当した取得の開始時刻。 */
    ulong slowReadStarted;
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
        budget.reset();
        statistics.reset();
    }

    /**
     * 記録のあるAPI・呼出元だけを遅延ログの出力周期に合わせて返す。
     */
    static string takeLog(const ulong fromNow) {
        if (!enabled || statistics.started == 0) {
            return "";
        }

        string message = DrawSyncLogFormatter::format(statistics, fromNow);
        statistics.reset();

        return message;
    }

    /**
     * 描画の再利用率を求めるために、試行と成功を同じ窓で集計する。
     */
    static void recordFrame(const bool fromReused) {
        if (enabled) {
            statistics.frameChecks++;
            if (fromReused) {
                statistics.frameHits++;
            }
        }
    }

    /**
     * 時間足の成否とは別に、各波動を再利用できたか記録する。
     */
    static void recordWaveReuse(const int fromReason) {
        if (enabled && fromReason >= 0 && fromReason < ArraySize(statistics.waveReuse)) {
            statistics.waveReuse[fromReason]++;
        }
    }

    /**
     * 取得に失敗した表示範囲は変更なしの件数に含めない。
     */
    static void recordViewChange(const bool fromValid, const bool fromHorizontal, const bool fromFit) {
        if (!enabled) {
            return;
        }

        if (fromFit) {
            statistics.fitChanges++;
        } else if (fromValid && !fromHorizontal) {
            statistics.unchangedViews++;
        }
    }

    /**
     * 画面外のため省略した価格逆変換数を集計する。
     */
    static void recordOffscreenSkip() {
        if (enabled) {
            statistics.offscreenSkips++;
        }
    }

    /**
     * 可視範囲を再利用した描画イベント数を集計する。
     */
    static void recordRangeHit() {
        if (enabled) {
            statistics.rangeHits++;
        }
    }

    /**
     * 通常タイマー更新内だけ同期APIの累積待ち時間を集計する。
     */
    static void setTimerBudgetActive(const bool fromActive) {
        budget.setActive(fromActive && enabled);
    }

    /**
     * 今回のタイマー内で同期取得に20ms以上を要したか確認する。
     */
    static bool hasSlowReadSince(const ulong fromStarted) {
        return enabled && budget.hasSlowReadSince(fromStarted);
    }

    /**
     * 同期取得の遅延で見送った補助確認数を集計する。
     */
    static void recordSyncDeferral() {
        if (enabled) {
            statistics.syncDefers++;
        }
    }

    /**
     * 前回の計測対象API以降に描画キャッシュと上下FITが発行できた命令を数える。
     * MT5内部の未処理件数ではない。元の成否をそのまま呼出側へ返す。
     */
    static bool command(const bool fromSuccess) {
        if (enabled && fromSuccess) {
            statistics.countWrite();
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
        statistics.recordPhase(fromPhase, fromStarted, now);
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

        if (enabled && owner == syncAxis) {
            statistics.axisFinds++;
        } else if (enabled && owner == syncMarkers) {
            statistics.markerFinds++;
        }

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
    /** 同期取得の遅延判定。 */
    static DrawSyncBudget budget;

    /** 通常版の遅延診断が有効な場合true。 */
    static bool enabled;

    /** 現在の診断区間で集計中の時間と回数。 */
    static DrawSyncStatistics statistics;

    /** 現在の描画処理。 */
    static DrawSyncOwner owner;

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
        if (budget.observe(fromBefore, now)) {
            statistics.cumulativeLimits++;
        }

        statistics.recordApi(fromIndex, owner, fromBefore, now);
    }
};

DrawSyncBudget DrawSyncTiming::budget;
bool DrawSyncTiming::enabled = false;
DrawSyncStatistics DrawSyncTiming::statistics;
DrawSyncOwner DrawSyncTiming::owner = syncOther;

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
