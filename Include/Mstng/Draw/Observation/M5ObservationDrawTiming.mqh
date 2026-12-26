//+------------------------------------------------------------------+
//|                                      M5ObservationDrawTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_DRAW_TIMING_MQH
#define MSTNG_M5_OBSERVATION_DRAW_TIMING_MQH

/**
 * 保存観測の状態欄とパネル描画の重ならない計測区間を表す。
 */
enum M5ObservationDrawPhase {
    observationDrawLayout,
    observationDrawPrepare,
    observationDrawLabels,
    observationDrawCleanup,
    observationDrawPanel,
    observationDrawHeight,
    observationDrawPhaseCount
};

/**
 * 保存観測更新1回に含まれる描画の内訳を集計する。自身ではログを出力しない。
 * チャートAPIの待ち時間を含み、要求後の画面描画完了時間は計測しない。
 */
class M5ObservationDrawTiming {
public:
    /**
     * 未計測状態で初期化する。
     */
    M5ObservationDrawTiming() {
        this.reset();
    }

    /**
     * 更新開始時に前回の計測と件数を消去する。
     */
    void reset() {
        ArrayInitialize(this.elapsed, 0);
    }

    /**
     * 同じ更新内の同一区間を累積する。時刻が逆転した区間は加算しない。
     */
    void add(const M5ObservationDrawPhase fromPhase, const ulong fromStarted, const ulong fromEnded) {
        if (fromEnded >= fromStarted) {
            this.elapsed[fromPhase] += fromEnded - fromStarted;
        }
    }

    /**
     * 計測先がある場合だけ時計を読み、区間を集計して次の開始時刻を返す。
     */
    static ulong record(M5ObservationDrawTiming *fromTiming, const M5ObservationDrawPhase fromPhase,
            const ulong fromStarted) {
        if (fromTiming == NULL) {
            return fromStarted;
        }

        ulong ended = GetMicrosecondCount();
        fromTiming.add(fromPhase, fromStarted, ended);

        return ended;
    }

    /**
     * 外側のdrawMsを内訳と残余時間へ分解する。抑止されたログ用の文字列は作らない。
     * 幅と高さはdrawLayoutMsの内数。
     */
    string format(const ulong fromTotal) {
        ulong measured = 0;
        for (int i = 0; i < observationDrawPhaseCount; i++) {
            measured += this.elapsed[i];
        }

        ulong other = 0;
        if (fromTotal >= measured) {
            other = fromTotal - measured;
        }

        return StringFormat(" drawLayoutMs=%.1f drawPrepareMs=%.1f drawLabelsMs=%.1f drawCleanupMs=%.1f drawPanelMs=%.1f drawOtherMs=%.1f drawWidthMs=%.1f drawHeightMs=%.1f",
            (double)(this.elapsed[observationDrawLayout] + this.elapsed[observationDrawHeight]) / 1000.0,
            (double)this.elapsed[observationDrawPrepare] / 1000.0, (double)this.elapsed[observationDrawLabels] / 1000.0,
            (double)this.elapsed[observationDrawCleanup] / 1000.0, (double)this.elapsed[observationDrawPanel] / 1000.0,
            (double)other / 1000.0, (double)this.elapsed[observationDrawLayout] / 1000.0,
            (double)this.elapsed[observationDrawHeight] / 1000.0);
    }

private:
    /** 各区間の合計マイクロ秒。更新内で複数回描画した場合も累積する。 */
    ulong elapsed[observationDrawPhaseCount];
};

#endif
