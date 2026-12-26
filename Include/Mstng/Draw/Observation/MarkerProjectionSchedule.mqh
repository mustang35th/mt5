//+------------------------------------------------------------------+
//|                                     MarkerProjectionSchedule.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_MARKER_PROJECTION_SCHEDULE_MQH
#define MSTNG_MARKER_PROJECTION_SCHEDULE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Observation\MarkerProjection.mqh>

/**
 * 通常チャートのタイマー内だけ、保存マーカーの座標変換を分散する。
 * 表示条件が取得できない間は検証済みの配置だけを短時間維持し、3秒経過時に直接変換する。
 */
class MarkerProjectionSchedule {
public:
    /**
     * タイマー以外の操作・テスターは即時描画を維持する。
     */
    static void setTimer(const bool fromEnabled) {
        enabled = fromEnabled;
        if (enabled) {
            timerId++;
        }
    }

    /**
     * 表示対象・価格の消失時は以前の保留を破棄する。
     */
    void reset() {
        this.clearSlice();
        this.failures = 0;
        this.attemptTick = 0;
        this.waiting = false;
    }

    /**
     * 実際に分割した処理を破棄する場合だけ、理由を1回記録する。
     */
    void cancel(const ENUM_DRAW_CHECK_DETAIL fromReason) {
        if (this.nextTarget > 0) {
            DrawWorkload::recordCheck(fromReason);
        }

        this.reset();
    }

    /**
     * 復帰確認を次の保存表示更新で優先する。
     */
    bool hasPending() { return this.waiting || this.nextTarget > 0; }

    /**
     * 次に処理する代表一覧の添字。未着手または完了時は0。
     */
    int cursor() { return this.nextTarget; }

    /**
     * 同一タイマー内では分析後の復元要求があっても残りの変換を重ねない。
     */
    bool alreadyDeferred() {
        return enabled && this.nextTarget > 0 && this.pausedTimer == timerId;
    }

    /**
     * 3点の実測で変換回数が減り、直前の配置と同じ表示範囲・寸法の場合だけ再照合する。
     */
    bool canVerifyView(const int fromWidth, const int fromHeight, const int fromCount,
            const long fromRevision, const ulong fromTick) {
        return enabled && fromCount > 3 && this.count == fromCount && this.width == fromWidth
            && this.height == fromHeight && this.viewRevision == fromRevision
            && (this.failures == 0 || this.withinRetryInterval(fromTick));
    }

    /**
     * 対象範囲や上下FITに変更があれば、途中まで作った座標を使わない。
     */
    bool matchesRange(const int fromWidth, const int fromHeight, const int fromCount, const long fromRevision,
            ENUM_DRAW_CHECK_DETAIL &fromReason) {
        if (!enabled || this.nextTarget == 0) {
            fromReason = markerCancelOther;

            return false;
        }

        if (this.count != fromCount) {
            fromReason = markerCancelRecords;

            return false;
        }

        fromReason = markerCancelView;

        return this.width == fromWidth && this.height == fromHeight && this.viewRevision == fromRevision;
    }

    /**
     * 価格軸を取得できない場合に備え、直接変換した両端の実測値を保持する。
     */
    void capture(const datetime fromTime, const double fromLow, const int fromX, const int fromY) {
        this.last.barTime = fromTime;
        this.last.low = fromLow;
        this.last.positionX = fromX;
        this.last.positionY = fromY;
        if (this.first.barTime == 0) {
            this.first = this.last;
        }
    }

    /**
     * 表示条件が引き続き不明な場合は実測で両端の移動も確認する。
     */
    bool matchesAnchors(const long fromChartId) {
        return this.first.barTime == 0 || (this.matchesPoint(fromChartId, this.first)
            && (this.last.barTime == this.first.barTime || this.matchesPoint(fromChartId, this.last)));
    }

    /**
     * 同期APIの実行中は中断せず、20msに達した項目を終えた後で残りを次回に回す。
     */
    bool pauseIfDue(const ulong fromStarted, const int fromNext, const int fromCount,
            const int fromWidth, const int fromHeight, const long fromRevision) {
        if (!enabled || fromNext >= fromCount || GetMicrosecondCount() - fromStarted < 20000) {
            return false;
        }

        if (this.nextTarget == 0) {
            this.firstSliceStarted = fromStarted;
        }

        this.nextTarget = fromNext;
        this.rememberRange(fromCount, fromWidth, fromHeight, fromRevision);
        this.pausedTimer = timerId;
        DrawWorkload::recordMarkerDeferred(fromCount - fromNext);

        return true;
    }

    /**
     * 分割時のみ、最初の変換開始から最終点までの待ち時間を含む経過時間を記録する。
     */
    void finishSlice(const int fromCount, const int fromWidth, const int fromHeight, const long fromRevision) {
        if (this.nextTarget > 0) {
            ulong now = GetMicrosecondCount();
            if (now >= this.firstSliceStarted) {
                DrawWorkload::recordMarkerCompletion((now - this.firstSliceStarted) / 1000);
            }
        }

        this.rememberRange(fromCount, fromWidth, fromHeight, fromRevision);
        this.clearSlice();
    }

    /**
     * 表示条件の再取得には成功した時点で即時復帰する。
     * 検証に失敗した配置は直ちに直接変換し、以降は同一の短い区間で全点を何度も変換しない。
     */
    bool holdView(const bool fromValid, const ulong fromTick, const bool fromVerified, const bool fromComplete) {
        this.waiting = false;
        if (fromValid || !enabled) {
            this.reset();

            return false;
        }

        this.failures++;
        DrawWorkload::recordMarkerFailures(this.failures);
        if (fromVerified) {
            if (this.failures == 1) {
                this.attemptTick = fromTick;
            }

            DrawWorkload::recordCheck(markerViewVerified);

            return false;
        }

        if (!fromComplete && this.failures > 1 && this.withinRetryInterval(fromTick)) {
            this.waiting = true;
            DrawWorkload::recordCheck(markerViewHold);

            return true;
        }

        this.attemptTick = fromTick;

        return false;
    }

private:
    /** 通常チャートのタイマー内だけ有効。 */
    static bool enabled;

    /** 通常チャートのタイマーを識別する通し番号。 */
    static ulong timerId;

    /** 前回の保留を決めたタイマー番号。 */
    ulong pausedTimer;

    /** 最初の分割処理で座標変換を開始した時刻（マイクロ秒）。 */
    ulong firstSliceStarted;

    /** 次に座標変換する表示対象の添字。 */
    int nextTarget;

    /** 分割中または直前に配置した表示対象の件数。 */
    int count;

    /** 配置時の画面幅。 */
    int width;

    /** 配置時の画面高さ。 */
    int height;

    /** 画面変更・上下FITの通し番号。 */
    long viewRevision;

    /** 表示条件が不明な場合の先頭座標。 */
    MarkerProjection first;

    /** 表示条件が不明な場合の直近座標。 */
    MarkerProjection last;

    /** 表示条件の連続取得失敗回数。 */
    int failures;

    /** 最初の検証または最後の全点直接変換を開始した時刻。 */
    ulong attemptTick;

    /** 表示条件の再取得を待っている場合true。 */
    bool waiting;

    /**
     * 復元候補の検証と直接変換の保留で同じ期限を使う。
     */
    bool withinRetryInterval(const ulong fromTick) {
        return fromTick >= this.attemptTick && fromTick - this.attemptTick < 3000;
    }

    /**
     * 途中結果の再開と完了済み配置の検証に使う条件を保存する。
     */
    void rememberRange(const int fromCount, const int fromWidth, const int fromHeight, const long fromRevision) {
        this.count = fromCount;
        this.width = fromWidth;
        this.height = fromHeight;
        this.viewRevision = fromRevision;
    }

    /**
     * 連続失敗の抑制時刻を残し、処理中の座標と計測開始時刻だけを解除する。
     */
    void clearSlice() {
        this.nextTarget = 0;
        this.first.barTime = 0;
        this.firstSliceStarted = 0;
    }

    /**
     * 表示位置の変化や変換失敗を検出する。
     */
    bool matchesPoint(const long fromChartId, const MarkerProjection &fromPoint) {
        int positionX = 0;
        int positionY = 0;

        return DrawSyncTiming::project(fromChartId, 0, fromPoint.barTime, fromPoint.low, positionX, positionY)
            && positionX == fromPoint.positionX && positionY == fromPoint.positionY;
    }
};

bool MarkerProjectionSchedule::enabled = false;
ulong MarkerProjectionSchedule::timerId = 0;

#endif // MSTNG_MARKER_PROJECTION_SCHEDULE_MQH
