//+------------------------------------------------------------------+
//|                                            DrawChartActivity.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CHART_ACTIVITY_MQH
#define MSTNG_DRAW_CHART_ACTIVITY_MQH

#include <Mstng\Common\DrawSyncPolicy.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawChartVisibility.mqh>

/**
 * 波動とパネルの描画保留を管理し、表示状態別の処理時間を記録する。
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

        DrawWorkload::recordOperation(visibility.getState(), (ulong)MathRound(fromMilliseconds * 1000.0));
    }

    /**
     * 通常版だけが描画抑制を開始する。背面は通常タイマーごとに前面復帰を確認する。
     * 並べて表示できる通常サイズの窓や取得失敗時は描画を続ける。
     */
    static ulong pollDisplay(const ulong fromNow) {
        visibility.refresh(fromNow);
        beginRestore();

        return restoreStartedUs;
    }

    /**
     * クリック直後は前回の背面判定を使わず、次のタイマーで再確認する。
     */
    static void noticeInteraction() {
        visibility.reset();
        beginRestore();
    }

    /**
     * 通常M1の判定済み新規足を、表示中の背面窓でだけ次のタイマー以降に分散する。
     * 分析結果への参照は保持せず、別の描画や次の分析で予約を取り消す。
     */
    static bool queueRegular(const datetime fromBar) {
        if (fromBar <= 0 || !behind() || visibility.canDefer() || wavesPending || restoreStartedUs != 0) {
            return false;
        }

        regularBar = fromBar;
        regularTick = GetTickCount64();
        // 通常の1秒タイマーで1～3回後に分かれるよう、端末とチャートの組ごとに割り当てる。
        regularDelay = 250 + (DrawSyncPolicy::getDisplayShift() % 3) * 1000;
        DrawWorkload::recordCheck(regularDrawQueued);

        return true;
    }

    /**
     * 新しい分析または描画で置き換わった予約を破棄する。
     */
    static void cancelRegular() {
        if (regularBar > 0) {
            regularBar = 0;
            DrawWorkload::recordCheck(regularDrawMerged);
        }
    }

    /**
     * 前面では期限を待たず、非表示に移った場合は既存の復元要求に合流する。
     */
    static bool takeRegular() {
        if (regularBar <= 0) {
            return false;
        }

        if (visibility.canDefer()) {
            regularBar = 0;
            deferWaveDraw();

            return false;
        }

        ulong now = GetTickCount64();
        if (behind() && now >= regularTick && now - regularTick < regularDelay) {
            return false;
        }

        datetime bar = regularBar;
        regularBar = 0;
        if (iTime(_Symbol, _Period, 0) != bar) {
            DrawWorkload::recordCheck(regularDrawExpired);

            return false;
        }

        if (now >= regularTick) {
            DrawWorkload::recordStatus(regularDrawWaitUs, regularDrawWaitMaxUs, (now - regularTick) * 1000);
        }

        return true;
    }

    /**
     * 波動の再描画と上下FITの更新をまとめて保留する。
     */
    static bool deferWaveDraw() { return deferWaves(false); }

    /**
     * 待機中の上下FIT確認を保留する。
     */
    static bool deferIdleFit() { return deferWaves(true); }

    /**
     * 波動・上下FITの復帰には分析結果への参照を保持せず、要求だけを残す。
     */
    static bool deferWaves(const bool fromFitOnly) {
        if (!visibility.canDefer()) {
            if (!fromFitOnly && behind()) {
                DrawWorkload::recordCheck(backgroundVisibleWave);
            } else if (!fromFitOnly && visibility.getState() == workloadTimerUnknown) {
                DrawWorkload::recordCheck(unknownDisplayWave);
            }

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
        if (!visibility.canDefer()) {
            return false;
        }

        // 保留中はティックのたびに同じ要求を重複計上しない。
        if (!panelPending) {
            DrawWorkload::recordCheck(backgroundPanelSkip);
            panelPending = true;
        }

        return true;
    }

    /**
     * 失敗したバッチと削除通知の照合途中は、復帰の完了に含めない。
     */
    static void panelDrawn(const bool fromComplete) {
        if (restoreStartedUs != 0 || panelPending) {
            panelPending = !fromComplete;
        }
    }

    /**
     * 前面で分析描画が済んでいない場合だけ復元する。
     */
    static bool needsWaves() { return wavesPending && !visibility.canDefer(); }

    /**
     * 通常の分析描画で復元できた場合も追加描画を省く。
     */
    static void wavesDrawn(const bool fromComplete = true) {
        cancelRegular();
        wavesPending = false;
        // 再試行は既存の描画処理に任せ、計測だけ継続する。
        waveRestoreIncomplete = restoreStartedUs != 0 && !fromComplete;
    }

    /**
     * 復帰検出から描画バッチ確定までを記録する。
     */
    static void finishDisplay() {
        if (restoreStartedUs == 0 || wavesPending || waveRestoreIncomplete || panelPending) {
            return;
        }

        ulong finished = GetMicrosecondCount();
        if (finished >= restoreStartedUs) {
            DrawWorkload::recordCheck(frontRestoreCount);
            DrawWorkload::recordStatus(frontRestoreUs, frontRestoreMaxUs, finished - restoreStartedUs);
        }

        restoreStartedUs = 0;
    }

    /**
     * 最小化を確認できた場合だけ補完確認の間隔を延長する。
     */
    static bool minimized() { return visibility.getState() == workloadTimerMinimized; }

    /**
     * 定期取得済みのチャート状態で背面と確認できた場合だけtrue。
     */
    static bool behind() { return visibility.isBehind(); }

    /**
     * 補助処理を分散できる背面・最小化状態。並列表示中の窓も含む。
     */
    static bool isBackground() { return behind() || minimized(); }

    /**
     * 取得済みの表示状態だけを使い、未判定の描画は全体集計だけに残す。
     */
    static void recordWave(const ulong fromElapsed) {
        if (visibility.getState() == workloadTimerTop) {
            DrawWorkload::recordOperation(workloadWaveFront, fromElapsed);
        } else if (isBackground()) {
            DrawWorkload::recordOperation(workloadWaveBackground, fromElapsed);
        }
    }

private:
    /** チャートの表示状態。 */
    static DrawChartVisibility visibility;

    /** 前面復帰時に波動と上下FITを更新する要求。 */
    static bool wavesPending;

    /** 前面復帰時にパネルを更新する要求。 */
    static bool panelPending;

    /** 通常描画を予約した判定済みM1足。 */
    static datetime regularBar;

    /** 通常描画の予約時刻（ミリ秒）。 */
    static ulong regularTick;

    /** 通常描画を分散する待ち時間（ミリ秒）。 */
    static ulong regularDelay;

    /** 初回の復帰検出時刻。未計測時は0。 */
    static ulong restoreStartedUs;

    /** 端点やラベルなどの再試行を待つ計測用の状態。 */
    static bool waveRestoreIncomplete;

    /**
     * 同じ復帰の再試行では開始時刻を保ち、再び背面に隠れたら計測を破棄する。
     */
    static void beginRestore() {
        if (visibility.canDefer()) {
            restoreStartedUs = 0;
            waveRestoreIncomplete = false;

            return;
        }

        if (restoreStartedUs == 0 && (wavesPending || panelPending)) {
            restoreStartedUs = GetMicrosecondCount();
        }
    }
};

DrawChartVisibility DrawChartActivity::visibility;
datetime DrawChartActivity::regularBar = 0;
ulong DrawChartActivity::regularTick = 0;
ulong DrawChartActivity::regularDelay = 0;
bool DrawChartActivity::wavesPending = false;
bool DrawChartActivity::panelPending = false;
ulong DrawChartActivity::restoreStartedUs = 0;
bool DrawChartActivity::waveRestoreIncomplete = false;

#endif // MSTNG_DRAW_CHART_ACTIVITY_MQH
