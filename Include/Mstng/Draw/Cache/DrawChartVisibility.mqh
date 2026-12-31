//+------------------------------------------------------------------+
//|                                          DrawChartVisibility.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_VISIBILITY_MQH
#define MSTNG_DRAW_CHART_VISIBILITY_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkloadGroup.mqh>

/** 通常の表示状態の再取得間隔（ミリ秒）。 */
const ulong drawActivityPollMs = 5000;

/** 表示可能な窓で同じ状態を連続確認した後の再取得間隔（ミリ秒）。 */
const ulong drawActivityStablePollMs = 10000;

/** 描画保留中の前面復帰の確認間隔（ミリ秒）。 */
const ulong drawActivityResumePollMs = 750;

/** 並べて表示した背面窓で、非最大化の確認結果だけを再利用する期限（ミリ秒）。 */
const ulong drawActivityTiledMs = 15000;

/**
 * チャートの表示状態を取得し、背面でも並列表示される窓と描画を保留できる窓を区別する。
 */
class DrawChartVisibility {
public:
    /**
     * 初回取得までは描画を許可する。
     */
    DrawChartVisibility() {
        this.reset();
    }

    /**
     * 操作直後は再取得するまで過去の背面判定を使わない。
     */
    void reset() {
        this.stable = false;
        this.sampled = 0;
        this.tiledTick = 0;
        this.state = workloadTimerUnknown;
        this.deferred = false;
    }

    /**
     * 保留中だけ取得間隔を短縮する。時刻が巻き戻った場合も再取得する。
     */
    void refresh(const ulong fromNow, const bool fromAllowStable = false) {
        if (this.sampled > 0 && fromNow >= this.sampled && fromNow - this.sampled < this.pollInterval(fromAllowStable)) {
            return;
        }

        ENUM_DRAW_WORKLOAD_GROUP previous = this.state;
        bool continuous = this.sampled > 0 && fromNow >= this.sampled && !this.deferred;
        this.sampled = fromNow;
        this.state = this.readState();
        this.stable = continuous && this.state == previous && this.state != workloadTimerUnknown;
        this.deferred = this.state == workloadTimerMinimized;
        if (!this.isBehind()) {
            this.tiledTick = 0;

            return;
        }

        // 非最大化の再利用中も前面と最小化を確認し、表示中の窓の描画を止めない。
        if (this.tiledTick > 0 && fromNow >= this.tiledTick && fromNow - this.tiledTick < drawActivityTiledMs) {
            return;
        }

        this.tiledTick = 0;
        long maximized = 0;
        if (DrawSyncTiming::chartInteger(0, CHART_IS_MAXIMIZED, 0, maximized)) {
            this.deferred = maximized != 0;
            if (!this.deferred) {
                this.tiledTick = fromNow;
            }
        } else {
            this.stable = false;
        }
    }

    /**
     * タイマーの計測区分を返す。
     */
    ENUM_DRAW_WORKLOAD_GROUP getState() const { return this.state; }

    /**
     * 最小化を除き、背面と確認できた窓かを返す。
     */
    bool isBehind() const { return this.sampled > 0 && this.state == workloadTimerBehind; }

    /**
     * 最小化または最大化表示中の背面と確認できた場合だけ保留する。
     */
    bool canDefer() const { return this.deferred; }

private:
    /** 表示を保留していない窓で前回と同じ状態を確認した場合true。 */
    bool stable;

    /** 前回の確認時刻（ミリ秒）。 */
    ulong sampled;

    /** 非最大化を確認した時刻（ミリ秒）。 */
    ulong tiledTick;

    /** 直近の表示状態。 */
    ENUM_DRAW_WORKLOAD_GROUP state;

    /** 描画を保留できる場合true。 */
    bool deferred;

    /**
     * 復帰待ちを優先し、安定した窓は予約元が許可した場合だけ確認間隔を延ばす。
     */
    ulong pollInterval(const bool fromAllowStable) const {
        if (this.deferred) {
            return drawActivityResumePollMs;
        }

        if (fromAllowStable && this.stable) {
            return drawActivityStablePollMs;
        }

        return drawActivityPollMs;
    }

    /**
     * 補助描画の分散と定期確認に使う。分析・判定の実行間隔は変えない。
     */
    ENUM_DRAW_WORKLOAD_GROUP readState() {
        long value = 0;
        if (!DrawSyncTiming::chartInteger(0, CHART_IS_MINIMIZED, 0, value)) {
            return workloadTimerUnknown;
        }

        if (value != 0) {
            return workloadTimerMinimized;
        }

        if (!DrawSyncTiming::chartInteger(0, CHART_BRING_TO_TOP, 0, value)) {
            return workloadTimerUnknown;
        }

        if (value != 0) {
            return workloadTimerTop;
        }

        return workloadTimerBehind;
    }
};

#endif // MSTNG_DRAW_CHART_VISIBILITY_MQH
