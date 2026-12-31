//+------------------------------------------------------------------+
//|                                           WaveDrawReuseState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_WAVE_DRAW_REUSE_STATE_MQH
#define MSTNG_WAVE_DRAW_REUSE_STATE_MQH

#include <Mstng\Common\DrawWorkloadCounters.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Wave\DrawWaveObjectCache.mqh>
#include <Mstng\Draw\Wave\ElliotDrawOptions.mqh>
#include <Mstng\Draw\Wave\Label\ElliotWaveLabelCaches.mqh>
#include <Mstng\Draw\Wave\WaveDrawRecoveryState.mqh>

/**
 * 波動オブジェクトとZigZag線の反映結果をまとめる。
 */
struct WaveDrawCompletion {
    /** 波動オブジェクトの反映に成功したか */
    bool objectsApplied;

    /** ラベル配置に再試行が必要か */
    bool labelsPending;

    /** ZigZag線の反映に成功したか */
    bool linesApplied;

    /** 端点を含むZigZag線の描画が完了したか */
    bool linesComplete;
};

/**
 * 直前に反映できた波動の表示条件を保持する。分析結果や描画先への参照は保持しない。
 */
class WaveDrawReuseState {
public:
    /**
     * 最初の描画では必ず波動を反映する。
     */
    WaveDrawReuseState() {
        this.invalidate();
    }

    /**
     * 画面の余白変更・履歴再取得・手動編集などの後は再描画を必須にする。
     */
    void invalidate() {
        this.ready = false;
        this.labelsPending = false;
    }

    /**
     * 線の反映に成功した場合、端点とラベルが共に未完了でも水平線とFEを保持する。
     * ZigZag線だけの再描画に成功した場合は、前回の波動の表示条件を維持する。
     */
    void finishRender(const ElliotDrawOptions &fromOptions, const ENUM_DRAW_CHECK_DETAIL fromReason,
            const WaveDrawCompletion &fromResult, const bool fromCleanupPending, WaveDrawRecoveryState &fromRecovery) {
        bool reusable = fromResult.objectsApplied && fromResult.linesApplied && !fromCleanupPending
            && (!fromRecovery.isPending() || fromRecovery.hasWaveCheck());
        if (!reusable || fromReason != waveRenderZigZag) {
            this.finish(fromOptions, reusable, fromResult.labelsPending);
        }
    }

    /**
     * 線やオブジェクトの反映に失敗した場合は以前の結果を使わない。
     * ラベル配置だけが未完了なら次回もラベルの再試行を必須にする。
     */
    void finish(const ElliotDrawOptions &fromOptions, const bool fromComplete, const bool fromLabelsPending = false) {
        if (!fromComplete) {
            this.invalidate();

            return;
        }

        this.labelsPending = fromLabelsPending;
        this.options = fromOptions;
        this.viewRevision = DrawChartViewCache::getViewRevision();
        this.ready = true;
    }

    /**
     * 波動オブジェクトとラベルの反映が完了した場合にtrueを返す。
     */
    bool isComplete() const { return this.ready && !this.labelsPending; }

    /**
     * 波動の再描画が必要な理由を返す。省略候補だけが続いて消失確認に進む。
     * 描画経路と保留状態を先に判定し、表示条件が変わっていれば座標の照合を省く。
     */
    ENUM_DRAW_CHECK_DETAIL evaluate(const WaveDrawSource fromSource, const ElliotDrawOptions &fromOptions,
            const bool fromRetryPending, const DrawWaveObjectCache &fromObjects, ElliotWaveLabelCaches &fromLabels) const {
        if (fromSource == waveSourceRepair) {
            return waveRenderRepair;
        }

        if (fromSource == waveSourceChart) {
            return waveRenderChart;
        }

        if (fromSource == waveSourceAnalysis) {
            return waveRenderAnalysis;
        }

        if (fromRetryPending || !this.ready || fromOptions.infoVisible) {
            return waveRenderRetry;
        }

        if (this.viewRevision != DrawChartViewCache::getViewRevision() || !this.options.matchesWaves(fromOptions)
                || !fromObjects.matchesDpi()) {
            return waveRenderView;
        }

        if (this.labelsPending) {
            if (!fromLabels.matchesDrawnSeries()) {
                return waveRenderView;
            }

            return waveRenderLabels;
        }

        if (!fromLabels.matchesDrawnView()) {
            return waveRenderView;
        }

        return waveRenderSkipped;
    }

private:
    /** 波動と線の反映が完了し、再利用を検討できる場合true。 */
    bool ready;

    /** ラベルの配置だけが未完了で、反映済みの線を再利用できる場合true。 */
    bool labelsPending;

    /** 最後に反映できた波動の画面変更番号。 */
    long viewRevision;

    /** 最後に反映できた波動の表示設定。 */
    ElliotDrawOptions options;
};

#endif // MSTNG_WAVE_DRAW_REUSE_STATE_MQH
