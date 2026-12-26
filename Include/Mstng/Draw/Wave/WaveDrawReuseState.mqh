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
    }

    /**
     * 失敗・保留を含む描画では、以前の成功結果も使わない。
     */
    void finish(const ElliotDrawOptions &fromOptions, const bool fromComplete) {
        if (!fromComplete) {
            this.invalidate();

            return;
        }

        this.options = fromOptions;
        this.viewRevision = DrawChartViewCache::getViewRevision();
        this.ready = true;
    }

    /**
     * 波動の再描画が必要な理由を返す。省略候補だけが続いて消失確認に進む。
     * 描画経路と保留状態を先に判定し、表示条件が変わっていれば座標の照合を省く。
     */
    ENUM_DRAW_CHECK_DETAIL evaluate(const WaveDrawSource fromSource, const ElliotDrawOptions &fromOptions,
            const bool fromRetryPending, const DrawWaveObjectCache &fromObjects, ElliotWaveLabelCaches &fromLabels) const {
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
                || !fromObjects.matchesDpi() || !fromLabels.matchesDrawnView()) {
            return waveRenderView;
        }

        return waveRenderSkipped;
    }

private:
    /** 波動と線の反映が完了し、再利用を検討できる場合true。 */
    bool ready;

    /** 最後に反映できた波動の画面変更番号。 */
    long viewRevision;

    /** 最後に反映できた波動の表示設定。 */
    ElliotDrawOptions options;
};

#endif // MSTNG_WAVE_DRAW_REUSE_STATE_MQH
