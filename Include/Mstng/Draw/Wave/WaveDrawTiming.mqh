//+------------------------------------------------------------------+
//|                                               WaveDrawTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_WAVE_DRAW_TIMING_MQH
#define MSTNG_WAVE_DRAW_TIMING_MQH

/**
 * WaveDrawの描画区間と、waveDrawElliot内で繰り返し集計する区間。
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
    waveLabelPrepare,
    waveLabelLookup,
    waveLabelPoint,
    waveLabelText,
    waveLabelParent,
    waveLabelVertical,
    waveLabelMeasure,
    waveLabelRight,
    waveLabelRegister,
    waveLabelOther,
    waveLabelHigher,
    waveLabelCurrent,
    waveDrawPhaseCount
};

/**
 * 座標変換APIの実呼出しを集計する。失敗時の待ち時間も含める。
 */
struct WaveCoordinateTiming {
    /** キャッシュで省略できなかった呼出回数。 */
    long calls;

    /** 合計マイクロ秒。 */
    ulong total;

    /** 1回の最大マイクロ秒。 */
    ulong maximum;

    /**
     * 時計が巻き戻った場合は件数だけ記録する。
     */
    void record(const ulong fromStart, const ulong fromEnd) {
        this.calls++;
        if (fromEnd < fromStart) {
            return;
        }

        ulong duration = fromEnd - fromStart;
        this.total += duration;
        if (duration > this.maximum) {
            this.maximum = duration;
        }
    }
};

/**
 * 1回の波動描画内の座標再利用と逆変換の理由。表示条件の変化は重複して記録する。
 */
struct WaveLabelCacheStats {
    /** 基準点キャッシュの準備を開始した場合true。 */
    bool active;

    /** 前回の有効な表示条件がない場合は1。 */
    int cold;

    /** 今回の表示条件またはキャッシュを準備できない場合は1。 */
    int invalid;

    /** 表示条件キーが変化した場合は1。価格範囲と先頭足の変化を含む。 */
    int view;

    /** 価格の上限または下限が変化した場合は1。 */
    int price;

    /** 左端の表示足番号が変化した場合は1。スクロール以外でも変化する。 */
    int first;

    /** 最新足時刻が変化した場合は1。 */
    int bar;

    /** 履歴本数が変化した場合は1。 */
    int bars;

    /** 他時間足との共有を含む基準点座標の再利用回数。 */
    int pointHits;

    /** 同一基準点と移動量で逆変換結果を再利用した回数。 */
    int offsetHits;

    /** 同じ縦座標の価格を再利用した回数。 */
    int rowHits;

    /** 行の再利用のうち、直前の描画から引き継いだ回数。 */
    int previousHits;

    /** 照合済みの換算式から価格を求めた回数。 */
    int scaleHits;

    /** 基準点の登録枠が満杯だった回数。 */
    int full;

    /** 基準点の座標取得に失敗した回数。 */
    int projectFail;

    /** 逆変換に失敗したかメイン窓の価格を取得できなかった回数。 */
    int inverseFail;

    /** 画面外のため直接逆変換した回数。 */
    int outside;

    /** Xがメイン窓外の逆変換回数。両軸が範囲外の場合は両方で数える。 */
    int outsideX;

    /** 移動後のYがメイン窓外の逆変換回数。 */
    int outsideY;

    /** 照合点数または照合範囲が足りず直接逆変換した回数。 */
    int sample;

    /** 丸め境界のため直接逆変換した回数。 */
    int rounding;

    /** 価格換算の無効化中に直接逆変換した回数。 */
    int disabled;

    /** MT5の逆変換結果と計算値が不一致になった回数。 */
    int mismatch;

    /** 最初に換算価格がずれた行。 */
    int mismatchRow;

    /** 実測価格と丸め後の計算価格の差。単位は0.001ポイント。 */
    int mismatchMilliPoints;

    /** 実測価格と丸め前の計算価格の差。単位は0.001ピクセル。 */
    int mismatchMilliPixels;

    /** 新規足で移動量を検証し引き継いだポイント数。 */
    int shiftedPoints;

    /** 最も長くかかったラベル描画の時間足（分）。 */
    int slowFrameMinutes;

    /** 最も長くかかったラベル描画の所要時間（マイクロ秒）。 */
    int slowFrameUs;

    /** 実測した複数行から丸め後の価格を一意に確定できた回数。 */
    int measuredHits;

    /** 異なる波動点の実測X・Y座標を組み合わせた回数。 */
    int axisHits;

    /** 表示上下限の計算値と実測値が1画素以上ずれた回数。 */
    int scaleDrift;

    /** 新規足の座標引継ぎを見送った理由。1=標本不足、2=変換失敗、3=縦位置、4=横移動量、5=表示または系列変更。 */
    int shiftRejected;
};

/**
 * 波動描画1回の内訳を計測する。遅延集計の最大値と同じ回だけを出力まで保持する。
 * チャートAPIの待ち時間を含み、画面への反映完了までは計測しない。
 */
class WaveDrawTiming {
public:
    /** 時計を追加で読まず、ラベル配置時に加算する今回の内訳。 */
    WaveLabelCacheStats labelCache;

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
        ZeroMemory(this.projection);
        ZeroMemory(this.inverse);
        ZeroMemory(this.labelCache);
        this.started = GetMicrosecondCount();
        this.previous = this.started;
        this.labelPrevious = this.started;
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

        if (fromPhase == waveDrawZigZag) {
            fromTiming.labelPrevious = now;
        } else if (fromPhase == waveDrawElliot && now >= fromTiming.labelPrevious) {
            fromTiming.elapsed[waveLabelOther] += now - fromTiming.labelPrevious;
        }
        fromTiming.previous = now;
    }

    /**
     * ラベル配置の区間を累積する。外側の波動描画の計測境界は動かさない。
     *
     * @return 時間足別の集計にも使用する区間終了時刻。計測無効なら0。
     */
    static ulong markLabel(WaveDrawTiming *fromTiming, const WaveDrawPhase fromPhase) {
        if (fromTiming == NULL) {
            return 0;
        }

        ulong now = GetMicrosecondCount();
        if (now >= fromTiming.labelPrevious) {
            fromTiming.elapsed[fromPhase] += now - fromTiming.labelPrevious;
        }
        fromTiming.labelPrevious = now;

        return now;
    }

    /**
     * setElliotの所要時間を現在足と上位足に分け、処理別の内訳とは別に集計する。
     */
    static void finishFrame(WaveDrawTiming *fromTiming, const ulong fromStart, const bool fromHigher,
            const int fromMinutes = 0) {
        if (fromTiming == NULL) {
            return;
        }

        ulong now = markLabel(fromTiming, waveLabelOther);
        if (now < fromStart) {
            return;
        }

        if (now - fromStart > (ulong)fromTiming.labelCache.slowFrameUs) {
            fromTiming.labelCache.slowFrameUs = (int)(now - fromStart);
            fromTiming.labelCache.slowFrameMinutes = fromMinutes;
        }

        if (fromHigher) {
            fromTiming.elapsed[waveLabelHigher] += now - fromStart;
        } else {
            fromTiming.elapsed[waveLabelCurrent] += now - fromStart;
        }
    }

    /**
     * 計測無効時は時計を読まず、座標変換前の時刻を取得する。
     */
    static ulong startConversion(WaveDrawTiming *fromTiming) {
        if (fromTiming == NULL) {
            return 0;
        }

        return GetMicrosecondCount();
    }

    /**
     * ラベルの計測境界を動かさず、基準点の変換と上下移動後の逆変換を分ける。
     */
    static void finishConversion(WaveDrawTiming *fromTiming, const ulong fromStart, const bool fromInverse) {
        if (fromTiming == NULL) {
            return;
        }

        ulong ended = GetMicrosecondCount();
        if (fromInverse) {
            fromTiming.inverse.record(fromStart, ended);
        } else {
            fromTiming.projection.record(fromStart, ended);
        }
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

        this.peakProjection = this.projection;
        this.peakInverse = this.inverse;
        this.peakCache = this.labelCache;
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

        return this.buildDrawLog()
            + this.buildLabelLog()
            + this.buildCacheLog()
            + this.buildConversionLog();
    }

private:
    /** 最大遅延と同じ描画回のキャッシュ内訳。 */
    WaveLabelCacheStats peakCache;

    /** 今回の時刻・価格から画面座標への変換。 */
    WaveCoordinateTiming projection;

    /** 今回の上下移動後の座標から価格への逆変換。 */
    WaveCoordinateTiming inverse;

    /** 波動描画が最も遅かった回の基準点変換。 */
    WaveCoordinateTiming peakProjection;

    /** 波動描画が最も遅かった回の逆変換。 */
    WaveCoordinateTiming peakInverse;

    /** 描画開始時刻。 */
    ulong started;

    /** 直前の計測境界。 */
    ulong previous;

    /** ラベル配置の直前の計測境界。 */
    ulong labelPrevious;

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

    /**
     * 最大遅延を記録した波動描画の処理別内訳を返す。
     */
    string buildDrawLog() {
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

    /**
     * 同じ描画回のラベル配置と時間足別の所要時間を返す。
     */
    string buildLabelLog() {
        return StringFormat(" ElliotLabelDetail(prepareMs=%.1f lookupMs=%.1f pointMs=%.1f textMs=%.1f parentMs=%.1f verticalMs=%.1f measureMs=%.1f rightMs=%.1f registerMs=%.1f otherMs=%.1f higherMs=%.1f currentMs=%.1f)",
            (double)this.peak[waveLabelPrepare] / 1000.0,
            (double)this.peak[waveLabelLookup] / 1000.0,
            (double)this.peak[waveLabelPoint] / 1000.0,
            (double)this.peak[waveLabelText] / 1000.0,
            (double)this.peak[waveLabelParent] / 1000.0,
            (double)this.peak[waveLabelVertical] / 1000.0,
            (double)this.peak[waveLabelMeasure] / 1000.0,
            (double)this.peak[waveLabelRight] / 1000.0,
            (double)this.peak[waveLabelRegister] / 1000.0,
            (double)this.peak[waveLabelOther] / 1000.0,
            (double)this.peak[waveLabelHigher] / 1000.0,
            (double)this.peak[waveLabelCurrent] / 1000.0);
    }

    /**
     * 座標変換と逆変換の回数・合計時間・最大時間を返す。
     */
    string buildConversionLog() {
        return StringFormat(" LabelConversion(projectCalls=%I64d projectMs=%.1f projectMaxMs=%.1f inverseCalls=%I64d inverseMs=%.1f inverseMaxMs=%.1f)",
            this.peakProjection.calls, (double)this.peakProjection.total / 1000.0,
            (double)this.peakProjection.maximum / 1000.0, this.peakInverse.calls,
            (double)this.peakInverse.total / 1000.0, (double)this.peakInverse.maximum / 1000.0);
    }

    /**
     * 対象の描画がある場合だけ、診断出力時にキャッシュ内訳を組み立てる。
     */
    string buildCacheLog() {
        if (!this.peakCache.active) {
            return "";
        }

        return StringFormat(" LabelCache(cold=%d invalid=%d view=%d price=%d first=%d bar=%d bars=%d pointHits=%d offsetHits=%d rowHits=%d scaleHits=%d full=%d projectFail=%d inverseFail=%d outside=%d sample=%d rounding=%d disabled=%d mismatch=%d previousHits=%d) LabelOutside(outsideX=%d outsideY=%d) LabelScale(row=%d milliPoints=%d milliPixels=%d shiftedPoints=%d) LabelPeak(minutes=%d elapsedUs=%d) LabelReuse(measured=%d axes=%d drift=%d shiftRejected=%d)",
            this.peakCache.cold, this.peakCache.invalid, this.peakCache.view, this.peakCache.price,
            this.peakCache.first, this.peakCache.bar, this.peakCache.bars, this.peakCache.pointHits,
            this.peakCache.offsetHits, this.peakCache.rowHits, this.peakCache.scaleHits, this.peakCache.full,
            this.peakCache.projectFail, this.peakCache.inverseFail, this.peakCache.outside, this.peakCache.sample,
            this.peakCache.rounding, this.peakCache.disabled, this.peakCache.mismatch, this.peakCache.previousHits,
            this.peakCache.outsideX, this.peakCache.outsideY, this.peakCache.mismatchRow,
            this.peakCache.mismatchMilliPoints, this.peakCache.mismatchMilliPixels, this.peakCache.shiftedPoints,
            this.peakCache.slowFrameMinutes, this.peakCache.slowFrameUs,
            this.peakCache.measuredHits, this.peakCache.axisHits, this.peakCache.scaleDrift, this.peakCache.shiftRejected);
    }
};

#endif // MSTNG_WAVE_DRAW_TIMING_MQH
