//+------------------------------------------------------------------+
//|                                               DrawSyncTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_SYNC_TIMING_MQH
#define MSTNG_DRAW_SYNC_TIMING_MQH

#include <Mstng\Common\DrawSyncBudget.mqh>
#include <Mstng\Common\DrawSyncLogFormatter.mqh>
#include <Mstng\Common\DrawSyncStatistics.mqh>
#include <Mstng\Common\DrawWorkload.mqh>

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
        DrawWorkload::reset(fromEnabled);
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
            DrawWorkload::recordOutside();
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
     * 通常タイマーで同期取得の合計が指定時間に達したか。
     */
    static bool waitReached(const ulong fromLimitUs) {
        return enabled && budget.reached(fromLimitUs);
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
     * 直前の同期読込以降に送信した描画命令数を返す。実キュー長とは区別する。
     */
    static ulong pendingCommandCount() {
        if (!enabled) {
            return 0;
        }

        return statistics.pendingWrites;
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
        if (enabled) {
            DrawWorkload::recordInverse(result, toWindow);
        }

        return result;
    }

    /**
     * オブジェクトの検索を計測する。巡回・削除通知の内訳は所有者別の集計と同じ計測値を使う。
     * @param fromPurpose 定期巡回または削除後の確認区分。通常の検索では追加計上しない。
     */
    static int findObject(const long fromChart, const string fromName,
            const ENUM_DRAW_WORKLOAD_GROUP fromPurpose = workloadGroupCount) {
        ulong before = begin();
        int result = ObjectFind(fromChart, fromName);
        ulong elapsed = record(syncFindObject, before);
        if (enabled) {
            DrawWorkload::recordFind(owner, fromName, elapsed, fromPurpose);
        }

        if (enabled && owner == syncAxis) {
            statistics.axisFinds++;
        } else if (enabled && owner == syncObservationStatus) {
            statistics.statusFinds++;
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
        ulong elapsed = record(syncObjectString, before);
        if (enabled && fromProperty == OBJPROP_TOOLTIP) {
            DrawWorkload::recordOperation(workloadTooltip, elapsed);
        }

        return result;
    }

    /**
     * チャート整数値の取得を計測する。
     */
    static bool chartInteger(const long fromChart, const ENUM_CHART_PROPERTY_INTEGER fromProperty,
            const int fromWindow, long &toValue) {
        ulong before = begin();
        bool result = ChartGetInteger(fromChart, fromProperty, fromWindow, toValue);
        ulong elapsed = record(syncChartInteger, before, (int)fromProperty);
        if (enabled) {
            DrawWorkload::recordInteger(fromProperty, elapsed);
            DrawWorkload::recordStatus(chartIntegerWaitUs, chartIntegerWaitMaxUs, elapsed);
            if (fromProperty == CHART_SCALEFIX || fromProperty == CHART_SCALEFIX_11
                    || fromProperty == CHART_SCALE_PT_PER_BAR) {
                DrawWorkload::recordCheck(fitModeReads);
                DrawWorkload::recordStatus(fitModeUs, fitModeMaxUs, elapsed);
            }
        }

        return result;
    }

    /**
     * チャート実数値の取得を計測する。
     */
    static bool chartDouble(const long fromChart, const ENUM_CHART_PROPERTY_DOUBLE fromProperty,
            const int fromWindow, double &toValue) {
        ulong before = begin();
        bool result = ChartGetDouble(fromChart, fromProperty, fromWindow, toValue);
        ulong elapsed = record(syncChartDouble, before, (int)fromProperty);
        if (enabled) {
            DrawWorkload::recordStatus(chartDoubleWaitUs, chartDoubleWaitMaxUs, elapsed);
        }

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
    static ulong record(const int fromIndex, const ulong fromBefore, const int fromProperty = -1) {
        if (!enabled) {
            return 0;
        }

        ulong now = GetMicrosecondCount();
        if (budget.observe(fromBefore, now)) {
            statistics.cumulativeLimits++;
        }

        statistics.recordApi(fromIndex, owner, fromBefore, now, fromProperty);
        if (now < fromBefore) {
            return 0;
        }

        // API単位で数え、描画全体や内訳との二重集計を避ける。
        ulong elapsed = now - fromBefore;
        if (elapsed >= 100000) {
            DrawWorkload::recordCheck(syncWait100);
            if (elapsed >= 500000) {
                DrawWorkload::recordCheck(syncWait500);
            }
        }

        return elapsed;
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
