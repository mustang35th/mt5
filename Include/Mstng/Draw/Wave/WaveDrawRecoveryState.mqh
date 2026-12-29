//+------------------------------------------------------------------+
//|                                        WaveDrawRecoveryState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_WAVE_DRAW_RECOVERY_STATE_MQH
#define MSTNG_WAVE_DRAW_RECOVERY_STATE_MQH

/** 遅延復帰後の次の待機時に実行する処理。 */
enum WaveRecoveryPhase {
    waveReady,
    waveCheckPending,
    waveRatePending,
    waveHistoryPending
};

/**
 * 遅延時の波動照合と補助表示の保留順を管理する。描画先と分析結果は保持しない。
 */
class WaveDrawRecoveryState {
public:
    /**
     * 初期化・再初期化時に予約を解除する。
     */
    void reset() {
        this.delayed = false;
        this.complete();
    }

    /**
     * 今回の分析で保留を許可するか設定する。分析終了後も予約は維持する。
     */
    void setDelayed(const bool fromDelayed) {
        this.delayed = fromDelayed;
    }

    /**
     * 初回と未完了の予約がある場合は全描画し、連続遅延での先送りを防ぐ。
     */
    void prepare(const bool fromCleanupPending) {
        if (this.delayed && !fromCleanupPending && !this.isPending()) {
            this.phase = waveCheckPending;
        } else {
            this.complete();
        }
    }

    /**
     * 補助表示がまだ完了していない場合true。
     */
    bool isPending() { return this.phase != waveReady; }

    /**
     * 次の待機時に最新の分析結果からラベルを再構築する。
     */
    void deferHistory() {
        this.phase = waveHistoryPending;
    }

    /**
     * 未反映のラベルがある間は存在確認より再描画を優先する。
     */
    bool hasDeferredHistory() { return this.phase == waveHistoryPending; }

    /**
     * 次の待機時に波動の消失確認が必要な場合true。
     */
    bool hasWaveCheck() { return this.phase == waveCheckPending; }

    /**
     * 消失確認を一度だけ取り出して補助表示待ちへ進める。
     */
    bool takeWaveCheck() {
        if (!this.hasWaveCheck()) {
            return false;
        }

        this.phase = waveRatePending;

        return true;
    }

    /**
     * 補助表示の完了または新しい描画の開始に合わせて予約を解除する。
     */
    void complete() {
        this.phase = waveReady;
    }

private:
    /** 遅延を伴う分析を実行中の場合true。 */
    bool delayed;

    /** 次の待機時に行う処理。 */
    WaveRecoveryPhase phase;
};

#endif // MSTNG_WAVE_DRAW_RECOVERY_STATE_MQH
