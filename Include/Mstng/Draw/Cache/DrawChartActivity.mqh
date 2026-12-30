//+------------------------------------------------------------------+
//|                                            DrawChartActivity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_ACTIVITY_MQH
#define MSTNG_DRAW_CHART_ACTIVITY_MQH

#include <Mstng\Common\DrawWorkload.mqh>

/**
 * 通常タイマーの表示状態を標本化する。取得不能時は描画を抑制しない。
 */
class DrawChartActivity {
public:
    /**
     * 画面状態の同期取得は最大15秒に1回。計測対象のタイマーだけを集計する。
     */
    static void recordTimer(const double fromMilliseconds) {
        if (!DrawWorkload::isActive()) {
            return;
        }

        ulong now = GetTickCount64();
        if (sampled == 0 || now < sampled || now - sampled >= 15000) {
            sampled = now;
            state = readState();
        }

        DrawWorkload::recordOperation(state, (ulong)MathRound(fromMilliseconds * 1000.0));
    }

    /**
     * 最小化を確認できた場合だけ補完確認の間隔を延長する。
     */
    static bool minimized() { return state == workloadTimerMinimized; }

    /**
     * 定期取得済みのチャート状態で背面と確認できた場合だけtrue。
     */
    static bool behind() { return sampled > 0 && state == workloadTimerBehind; }

    /**
     * 取得済みの表示状態だけを使い、未判定の描画は全体集計だけに残す。
     */
    static void recordWave(const ulong fromElapsed) {
        if (state == workloadTimerTop) {
            DrawWorkload::recordOperation(workloadWaveFront, fromElapsed);
        } else if (behind() || minimized()) {
            DrawWorkload::recordOperation(workloadWaveBackground, fromElapsed);
        }
    }

private:
    /** 前回確認時刻。 */
    static ulong sampled;

    /** 直近の表示状態。 */
    static ENUM_DRAW_WORKLOAD_GROUP state;

    /**
     * 補助描画の分散と定期確認に使う。分析・判定の実行間隔は変えない。
     */
    static ENUM_DRAW_WORKLOAD_GROUP readState() {
        long value = 0;
        if (!ChartGetInteger(0, CHART_IS_MINIMIZED, 0, value)) {
            return workloadTimerUnknown;
        }

        if (value != 0) {
            return workloadTimerMinimized;
        }

        if (!ChartGetInteger(0, CHART_BRING_TO_TOP, 0, value)) {
            return workloadTimerUnknown;
        }

        if (value != 0) {
            return workloadTimerTop;
        }

        return workloadTimerBehind;
    }
};

ulong DrawChartActivity::sampled = 0;
ENUM_DRAW_WORKLOAD_GROUP DrawChartActivity::state = workloadTimerUnknown;

#endif
