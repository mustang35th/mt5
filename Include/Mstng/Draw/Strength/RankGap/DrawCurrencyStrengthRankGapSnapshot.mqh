//+------------------------------------------------------------------+
//|                          DrawCurrencyStrengthRankGapSnapshot.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_SNAPSHOT_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_SNAPSHOT_MQH

/**
 * 最後に正常描画した範囲の順位差・時刻・両通貨順位。
 */
struct CurrencyStrengthRankGapSnapshotPoint {
    /** 順位差。欠損もそのまま保持する。 */
    double gap;

    /** チャート足時刻。 */
    double time;

    /** 基軸通貨順位。 */
    double baseRank;

    /** 決済通貨順位。 */
    double quoteRank;
};

/**
 * 描画対象と隣接足の値を比較し、画面外だけの更新を描画側で除外する。
 * スクロール・画面構成の変更判定は各描画クラスが別途行う。
 */
class DrawCurrencyStrengthRankGapSnapshot {
public:
    /**
     * 未描画状態で初期化する。
     */
    DrawCurrencyStrengthRankGapSnapshot() {
        this.ready = false;
        this.ranksReady = false;
    }

    /**
     * 順位差と時刻が最後に描画した範囲と同じか確認する。
     */
    bool matches(const double &fromGap[], const double &fromTime[], const int fromNewest, const int fromOldest) {
        int count = MathMax(0, fromOldest - fromNewest + 1);
        if (!this.ready || fromNewest < 0 || ArraySize(this.points) != count
                || fromOldest >= MathMin(ArraySize(fromGap), ArraySize(fromTime))) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            int index = fromNewest + i;
            if (this.points[i].gap != fromGap[index] || this.points[i].time != fromTime[index]) {
                return false;
            }
        }

        return true;
    }

    /**
     * 同じ順位差でも順位文字・矢印が変わるケースを確認する。
     */
    bool matchesRanks(const double &fromBaseRank[], const double &fromQuoteRank[], const int fromNewest) {
        int count = ArraySize(this.points);
        if (!this.ready || !this.ranksReady || fromNewest < 0
                || (count > 0 && fromNewest > MathMin(ArraySize(fromBaseRank), ArraySize(fromQuoteRank)) - count)) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            int index = fromNewest + i;
            if (this.points[i].baseRank != fromBaseRank[index] || this.points[i].quoteRank != fromQuoteRank[index]) {
                return false;
            }
        }

        return true;
    }

    /**
     * 正常描画後に順位差と時刻を保持する。失敗時は一致判定を無効にする。
     */
    bool capture(const double &fromGap[], const double &fromTime[], const int fromNewest, const int fromOldest) {
        this.ready = false;
        this.ranksReady = false;
        int count = MathMax(0, fromOldest - fromNewest + 1);
        if (fromNewest < 0 || fromOldest >= MathMin(ArraySize(fromGap), ArraySize(fromTime))
                || ArrayResize(this.points, count) != count) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            this.points[i].gap = fromGap[fromNewest + i];
            this.points[i].time = fromTime[fromNewest + i];
        }

        this.ready = true;

        return true;
    }

    /**
     * 同じ範囲の両通貨順位を正常描画後に保持する。
     */
    bool captureRanks(const double &fromBaseRank[], const double &fromQuoteRank[], const int fromNewest) {
        this.ranksReady = false;
        int count = ArraySize(this.points);
        if (!this.ready || fromNewest < 0
                || (count > 0 && fromNewest > MathMin(ArraySize(fromBaseRank), ArraySize(fromQuoteRank)) - count)) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            this.points[i].baseRank = fromBaseRank[fromNewest + i];
            this.points[i].quoteRank = fromQuoteRank[fromNewest + i];
        }

        this.ranksReady = true;

        return true;
    }

    /**
     * 描画終了時に保持値を解放する。
     */
    void clear() {
        ArrayFree(this.points);
        this.ready = false;
        this.ranksReady = false;
    }

private:
    /** 最後に描画した範囲の値。 */
    CurrencyStrengthRankGapSnapshotPoint points[];

    /** 順位差・時刻を保持できた場合true。 */
    bool ready;

    /** 両通貨順位も保持できた場合true。 */
    bool ranksReady;
};

#endif
