//+------------------------------------------------------------------+
//|                                      M5ObservationDrawTiming.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5_OBSERVATION_DRAW_TIMING_MQH
#define MSTNG_M5_OBSERVATION_DRAW_TIMING_MQH

#include <Mstng\Draw\Observation\MarkerProjection.mqh>

/**
 * 保存マーカー描画の重ならない計測区間を表す。
 */
enum M5ObservationDrawPhase {
    markerLayout,
    markerPrepare,
    markerRates,
    markerPosition,
    markerLabels,
    markerCleanup,
    markerPanel,
    markerHover,
    markerHeight,
    markerCheck,
    markerView,
    markerProjection,
    markerPhaseCount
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
        ArrayInitialize(this.positions, 0);
        this.attempted = 0;
        this.visible = 0;
        this.reusedPositions = 0;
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
     * 配置試行数と、ラベル設定・ヒット登録まで成功した目印数を数える。
     * 再利用した目印も含み、新規作成・プロパティ送信件数ではない。
     */
    void countMarker(const bool fromVisible) {
        this.attempted++;
        if (fromVisible) {
            this.visible++;
        }
    }

    /**
     * 画面外を含め、座標変換を省略できた回数を数える。
     */
    void countReusedPosition() {
        this.reusedPositions++;
    }

    /**
     * 配置対象ごとに1つの結果を数える。座標の再利用数には画面外の点も含む。
     */
    void countPosition(const MarkerPositionResult fromResult) {
        this.positions[fromResult]++;
        if (fromResult < markerMissCold) {
            this.countReusedPosition();
        }
    }

    /**
     * 外側のdrawMsを内訳と残余時間へ分解する。抑止されたログ用の文字列は作らない。
     * 幅と高さはdrawLayoutMs、描画前の存在確認はdrawLabelsMsの内数。
     * 座標キャッシュ準備と座標変換はdrawPositionMsの内数。
     * その他には色の組立・検索準備・失敗時の後始末・再描画要求などを含む。
     */
    string format(const ulong fromTotal) {
        ulong measured = 0;
        for (int i = 0; i < markerPhaseCount; i++) {
            measured += this.elapsed[i];
        }

        ulong other = 0;
        if (fromTotal >= measured) {
            other = fromTotal - measured;
        }

        return StringFormat(" drawLayoutMs=%.1f drawPrepareMs=%.1f drawRatesMs=%.1f drawPositionMs=%.1f drawLabelsMs=%.1f drawCleanupMs=%.1f drawPanelMs=%.1f drawHoverMs=%.1f drawOtherMs=%.1f positionsReused=%d markerAttempts=%d markersVisible=%d",
            (double)(this.elapsed[markerLayout] + this.elapsed[markerHeight]) / 1000.0,
            (double)this.elapsed[markerPrepare] / 1000.0,
            (double)this.elapsed[markerRates] / 1000.0,
            (double)(this.elapsed[markerPosition] + this.elapsed[markerView] + this.elapsed[markerProjection]) / 1000.0,
            (double)(this.elapsed[markerLabels] + this.elapsed[markerCheck]) / 1000.0,
            (double)this.elapsed[markerCleanup] / 1000.0,
            (double)this.elapsed[markerPanel] / 1000.0,
            (double)this.elapsed[markerHover] / 1000.0,
            (double)other / 1000.0, this.reusedPositions, this.attempted, this.visible)
            + StringFormat(" drawWidthMs=%.1f drawHeightMs=%.1f drawCheckMs=%.1f",
                (double)this.elapsed[markerLayout] / 1000.0, (double)this.elapsed[markerHeight] / 1000.0,
                (double)this.elapsed[markerCheck] / 1000.0)
            + StringFormat(" drawViewMs=%.1f drawProjectionMs=%.1f",
                (double)this.elapsed[markerView] / 1000.0, (double)this.elapsed[markerProjection] / 1000.0)
            + this.formatPositions();
    }

private:
    /** 各区間の合計マイクロ秒。更新内で複数回描画した場合も累積する。 */
    ulong elapsed[markerPhaseCount];

    /** 目印の配置を試みた件数。H1では代表観測だけを数える。 */
    int attempted;

    /** ラベル設定とヒット登録が成功した目印数。 */
    int visible;

    /** キャッシュから取得できた座標の件数。 */
    int reusedPositions;

    /** 配置対象ごとの再利用経路・再計算理由・欠測数。 */
    int positions[markerPositionResultCount];

    /**
     * 最長更新のログにだけ、今回発生した結果を出力する。
     */
    string formatPositions() {
        string names[markerPositionResultCount] = {"direct", "overlap", "scroll", "advance", "refresh",
            "cold", "series", "shape", "verify", "time", "low", "view", "storage", "noPrice"};
        string result = "";
        for (int i = 0; i < markerPositionResultCount; i++) {
            if (this.positions[i] <= 0) {
                continue;
            }

            if (result != "") {
                result += " ";
            }

            result += StringFormat("%s=%d", names[i], this.positions[i]);
        }

        if (result == "") {
            return "";
        }

        return " MarkerPos(" + result + ")";
    }
};

#endif
