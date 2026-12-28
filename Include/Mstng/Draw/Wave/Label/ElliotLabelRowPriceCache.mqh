//+------------------------------------------------------------------+
//|                                     ElliotLabelRowPriceCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_LABEL_ROW_PRICE_CACHE_MQH
#define MSTNG_DRAW_ELLIOT_LABEL_ROW_PRICE_CACHE_MQH

#include <Mstng\Draw\Wave\Label\ElliotLabelPriceScale.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>

/**
 * メイン窓の縦座標ごとに、上下FIT前の価格と再利用できる描画世代を管理する。
 */
class ElliotLabelRowPriceCache {
public:
    /**
     * 次回は表示条件を引き継がずに開始する。
     */
    void clear() {
        this.rowGeneration = 0;
        ArrayInitialize(this.rowKeys, -1);
    }

    /**
     * 直前と同じ価格範囲・高さで照合に成功した場合だけ実測行を残す。
     */
    void begin(const bool fromSameScale) {
        if (!fromSameScale || this.rowGeneration == INT_MAX) {
            this.clear();
        }

        this.rowGeneration++;
        this.confirmed = 0;
        this.lowRow = INT_MAX;
        this.highRow = -1;
    }

    /**
     * 同じ格納位置に複数の画面行が重なる場合、既存配列を4分割して空きか最古の行を使う。
     * 価格の再利用可否は行番号・描画世代・価格スケールで別途確認する。
     */
    int slotFor(const int fromRow) {
        int capacity = ArraySize(this.rowKeys);
        int primary = fromRow % capacity;
        if (this.rowKeys[primary] == fromRow) {
            return primary;
        }

        int selected = primary;
        for (int i = 1; i < 4; i++) {
            int slot = (primary + i * (capacity / 4)) % capacity;
            if (this.rowKeys[slot] == fromRow) {
                return slot;
            }

            if (this.rowKeys[selected] >= 0 && (this.rowKeys[slot] < 0
                    || this.rowGenerations[slot] < this.rowGenerations[selected])) {
                selected = slot;
            }
        }

        return selected;
    }

    /**
     * 同じ行に対応する価格を取得する。前回実測した行は今回の照合範囲にも反映する。
     */
    bool tryRowPrice(const int fromSlot, const int fromRow, ElliotLabelPriceScale &fromScale,
            WaveDrawTiming *fromTiming, double &fromPrice) {
        if (!this.canReuseRow(fromSlot, fromRow, fromScale)) {
            return false;
        }

        if (this.rowGenerations[fromSlot] != this.rowGeneration) {
            fromScale.includeVerifiedRow(fromRow);
            this.rowGenerations[fromSlot] = this.rowGeneration;
            if (fromTiming != NULL) {
                fromTiming.labelCache.previousHits++;
            }
        }

        if (fromTiming != NULL) {
            fromTiming.labelCache.rowHits++;
        }

        fromPrice = this.rowPrices[fromSlot];

        return true;
    }

    /**
     * 価格と実測・補間の区別を同一世代の行に保存する。
     */
    void store(const int fromSlot, const int fromRow, const double fromPrice, const bool fromMeasured) {
        // 前回の同じ行を実測し直したときだけ照合する。同一世代内の再利用は数えない。
        if (fromMeasured && this.confirmed >= 0 && this.rowKeys[fromSlot] == fromRow
                && this.rowGenerations[fromSlot] == this.rowGeneration - 1 && this.rowMeasured[fromSlot]) {
            if (this.rowPrices[fromSlot] != fromPrice) {
                this.confirmed = -1;
            } else {
                this.confirmed++;
                if (fromRow < this.lowRow) {
                    this.lowRow = fromRow;
                }

                if (fromRow > this.highRow) {
                    this.highRow = fromRow;
                }
            }
        }

        this.rowKeys[fromSlot] = fromRow;
        this.rowGenerations[fromSlot] = this.rowGeneration;
        this.rowMeasured[fromSlot] = fromMeasured;
        this.rowPrices[fromSlot] = fromPrice;
    }

private:
    /** 高さと価格範囲が同じ描画の世代番号。 */
    int rowGeneration;

    /** 今回再測定して一致した行数。差異を検出したら-1。 */
    int confirmed;

    /** 照合できた最小の行番号。 */
    int lowRow;

    /** 照合できた最大の行番号。 */
    int highRow;

    /** 各行の価格を最後に使用した世代。 */
    int rowGenerations[512];

    /** MT5の実測値だけ次の描画へ引き継ぎ、補間値は今回の描画内に限る。 */
    bool rowMeasured[512];

    /** 逆変換した縦座標。衝突時は実際の座標で照合する。 */
    int rowKeys[512];

    /** 縦座標に対応する上下FIT適用前の価格。 */
    double rowPrices[512];

    /**
     * 同じ描画内ではすぐに共有し、過去4回の実測分は現在の照合が有効な間だけ許可する。
     */
    bool canReuseRow(const int fromSlot, const int fromRow, const ElliotLabelPriceScale &fromScale) {
        if (this.rowKeys[fromSlot] != fromRow) {
            return false;
        }

        int generation = this.rowGenerations[fromSlot];

        return generation == this.rowGeneration
            || (generation < this.rowGeneration && this.rowGeneration - generation <= 4
                && this.rowMeasured[fromSlot] && fromScale.hasVerifiedRows())
            || (generation == this.rowGeneration - 1 && this.rowMeasured[fromSlot] && this.confirmed >= 3
                && fromRow > this.lowRow && fromRow < this.highRow && fromScale.canCheckMeasured());
    }
};

#endif // MSTNG_DRAW_ELLIOT_LABEL_ROW_PRICE_CACHE_MQH
