//+------------------------------------------------------------------+
//|                                            DrawChartActivity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_ACTIVITY_MQH
#define MSTNG_DRAW_CHART_ACTIVITY_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>

/**
 * 通常タイマーの表示状態を標本化する。取得不能時は描画を抑制しない。
 */
class DrawChartActivity {
public:
    /**
     * タイマー入口で取得した表示状態に、同じタイマーの処理時間を集計する。
     */
    static void recordTimer(const double fromMilliseconds) {
        if (!DrawWorkload::isActive()) {
            return;
        }

        DrawWorkload::recordOperation(state, (ulong)MathRound(fromMilliseconds * 1000.0));
    }

    /**
     * 通常版だけが描画抑制を開始する。背面は通常タイマーごとに前面復帰を確認する。
     * 並べて表示できる通常サイズの窓や取得失敗時は描画を続ける。
     */
    static ulong pollDisplay(const ulong fromNow) {
        if (sampled == 0 || fromNow < sampled || fromNow - sampled >= 5000
                || (deferred && fromNow - sampled >= 750)) {
            sampled = fromNow;
            state = readState();
            long maximized = 0;
            deferred = minimized() || (behind() && DrawSyncTiming::chartInteger(0, CHART_IS_MAXIMIZED, 0, maximized)
                && maximized != 0);
        }

        if (!deferred && (wavesPending || panelPending)) {
            return GetMicrosecondCount();
        }

        return 0;
    }

    /**
     * クリック直後は前回の背面判定を使わず、次のタイマーで再確認する。
     */
    static void noticeInteraction() {
        sampled = 0;
        state = workloadTimerUnknown;
        deferred = false;
    }

    /**
     * 波動・上下FITの復帰には分析結果への参照を保持せず、要求だけを残す。
     */
    static bool deferWaves(const bool fromFitOnly) {
        if (!deferred) {
            return false;
        }

        wavesPending = true;
        DrawWorkload::recordCheck(backgroundFitSkip);
        if (!fromFitOnly) {
            DrawWorkload::recordCheck(backgroundWaveSkip);
        }

        return true;
    }

    /**
     * パネルの現在・保存データは更新し、画面への反映だけを保留する。
     */
    static bool deferPanel() {
        // 保留中はティックのたびに同じ要求を重複計上しない。
        if (deferred && !panelPending) {
            DrawWorkload::recordCheck(backgroundPanelSkip);
        }

        panelPending = deferred;

        return deferred;
    }

    /**
     * 前面で分析描画が済んでいない場合だけ復元する。
     */
    static bool needsWaves() { return wavesPending && !deferred; }

    /**
     * 通常の分析描画で復元できた場合も追加描画を省く。
     */
    static void wavesDrawn() { wavesPending = false; }

    /**
     * 復帰検出から描画バッチ確定までを記録する。
     */
    static void finishDisplay(const ulong fromStarted) {
        if (fromStarted != 0 && !wavesPending && !panelPending) {
            DrawWorkload::recordCheck(frontRestoreCount);
            DrawWorkload::recordStatus(frontRestoreUs, frontRestoreMaxUs, GetMicrosecondCount() - fromStarted);
        }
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
    /** 背面または最小化を確認し、描画を保留できる状態。 */
    static bool deferred;

    /** 前面復帰時に波動と上下FITを更新する要求。 */
    static bool wavesPending;

    /** 前面復帰時にパネルを更新する要求。 */
    static bool panelPending;

    /** 前回確認時刻。 */
    static ulong sampled;

    /** 直近の表示状態。 */
    static ENUM_DRAW_WORKLOAD_GROUP state;

    /**
     * 補助描画の分散と定期確認に使う。分析・判定の実行間隔は変えない。
     */
    static ENUM_DRAW_WORKLOAD_GROUP readState() {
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

bool DrawChartActivity::deferred = false;
bool DrawChartActivity::wavesPending = false;
bool DrawChartActivity::panelPending = false;
ulong DrawChartActivity::sampled = 0;
ENUM_DRAW_WORKLOAD_GROUP DrawChartActivity::state = workloadTimerUnknown;

#endif
