//+------------------------------------------------------------------+
//|                                               WaveDrawTiming.mqh |
//+------------------------------------------------------------------+
#ifndef MSTNG_WAVE_DRAW_TIMING_MQH
#define MSTNG_WAVE_DRAW_TIMING_MQH

/**
 * WaveDraw内で順番に完了する描画区間。
 */
enum WaveDrawPhase {
    waveDrawFit,
    waveDrawCleanup,
    waveDrawRound,
    waveDrawZigZag,
    waveDrawElliot,
    waveDrawHorizontal,
    waveDrawFe,
    waveDrawApply,
    waveDrawToday,
    waveDrawClock,
    waveDrawBidAsk,
    waveDrawBackground,
    waveDrawView,
    waveDrawPhaseCount
};

/**
 * 波動描画1回の内訳を計測する。遅延集計の最大値と同じ回だけを出力まで保持する。
 * チャートAPIの待ち時間を含み、画面への反映完了までは計測しない。
 */
class WaveDrawTiming {
public:
    /**
     * 未出力の内訳がない状態で開始する。
     */
    WaveDrawTiming() {
        this.reset();
    }

    /**
     * チャートの再初期化時に保留中の内訳を破棄する。
     */
    void reset() {
        this.pending = false;
    }

    /**
     * 分析後の描画または再描画を開始する。再描画では上下FITを計測しない。
     */
    void begin(const bool fromAnalysis) {
        this.analysis = fromAnalysis;
        ArrayInitialize(this.elapsed, 0);
        this.started = GetMicrosecondCount();
        this.previous = this.started;
    }

    /**
     * 直前の境界からの経過時間を記録する。テスターでは時計を読まない。
     */
    static void mark(WaveDrawTiming *fromTiming, const WaveDrawPhase fromPhase) {
        if (fromTiming == NULL) {
            return;
        }

        ulong now = GetMicrosecondCount();
        if (now >= fromTiming.previous) {
            fromTiming.elapsed[fromPhase] = now - fromTiming.previous;
        }
        fromTiming.previous = now;
    }

    /**
     * 最後の計測境界までの合計マイクロ秒を返す。
     */
    ulong total() {
        if (this.previous < this.started) {
            return 0;
        }

        return this.previous - this.started;
    }

    /**
     * 遅延集計でWaveDrawの最大値が更新された時だけ内訳を退避する。
     */
    void keepPeak() {
        for (int i = 0; i < waveDrawPhaseCount; i++) {
            this.peak[i] = this.elapsed[i];
        }

        this.peakAnalysis = this.analysis;
        this.pending = true;
    }

    /**
     * SLOW_TIMING出力時だけ最大値の内訳を文字列にして取り出す。
     */
    string takeLog() {
        if (!this.pending) {
            return "";
        }

        this.pending = false;
        string path = "redraw";
        if (this.peakAnalysis) {
            path = "analysis";
        }

        return StringFormat(" WaveDrawDetail(path=%s fitMs=%.1f cleanupMs=%.1f roundMs=%.1f zigzagMs=%.1f elliotMs=%.1f horizontalMs=%.1f feMs=%.1f applyMs=%.1f todayMs=%.1f clockMs=%.1f bidAskMs=%.1f backgroundMs=%.1f viewMs=%.1f)",
            path, (double)this.peak[waveDrawFit] / 1000.0,
            (double)this.peak[waveDrawCleanup] / 1000.0,
            (double)this.peak[waveDrawRound] / 1000.0,
            (double)this.peak[waveDrawZigZag] / 1000.0,
            (double)this.peak[waveDrawElliot] / 1000.0,
            (double)this.peak[waveDrawHorizontal] / 1000.0,
            (double)this.peak[waveDrawFe] / 1000.0,
            (double)this.peak[waveDrawApply] / 1000.0,
            (double)this.peak[waveDrawToday] / 1000.0,
            (double)this.peak[waveDrawClock] / 1000.0,
            (double)this.peak[waveDrawBidAsk] / 1000.0,
            (double)this.peak[waveDrawBackground] / 1000.0,
            (double)this.peak[waveDrawView] / 1000.0);
    }

private:
    /** 描画開始時刻。 */
    ulong started;

    /** 直前の計測境界。 */
    ulong previous;

    /** 分析後の描画ならtrue。 */
    bool analysis;

    /** 今回の区間別経過マイクロ秒。 */
    ulong elapsed[waveDrawPhaseCount];

    /** 最大値を記録した回の区間別経過マイクロ秒。 */
    ulong peak[waveDrawPhaseCount];

    /** 最大値を記録した回が分析後の描画ならtrue。 */
    bool peakAnalysis;

    /** 未出力の内訳がある場合true。 */
    bool pending;
};

#endif // MSTNG_WAVE_DRAW_TIMING_MQH
