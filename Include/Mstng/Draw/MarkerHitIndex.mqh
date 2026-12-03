//+------------------------------------------------------------------+
//|                                               MarkerHitIndex.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MARKER_HIT_INDEX_MQH
#define MSTNG_DRAW_MARKER_HIT_INDEX_MQH

/**
 * 描画済みマーカーの座標・観測添字・検索順を一緒に管理する。
 * 同距離では描画順の先頭を選び、未描画の配列領域は検索しない。
 */
class MarkerHitIndex {
public:
    /**
     * 未描画の状態で初期化する。
     */
    MarkerHitIndex() {
        this.reset();
    }

    /**
     * 既存領域を残し、前回の当たり判定を解除する。
     */
    void reset() {
        this.markerCount = 0;
        this.markerXsSorted = false;
    }

    /**
     * 座標・添字の領域と検索状態を解放する。
     */
    void clear() {
        this.reset();
        ArrayFree(this.markerXs);
        ArrayFree(this.markerYs);
        ArrayFree(this.markerIndexes);
    }

    /**
     * 今回の描画に必要な領域を確保する。失敗時は検索対象を残さない。
     */
    bool reserve(const int fromCount) {
        this.reset();

        return ArrayResize(this.markerXs, fromCount) == fromCount
            && ArrayResize(this.markerYs, fromCount) == fromCount
            && ArrayResize(this.markerIndexes, fromCount) == fromCount;
    }

    /**
     * 描画できたマーカーだけを描画順に追加する。
     */
    bool add(const int fromRecordIndex, const int fromX, const int fromY) {
        if (this.markerCount >= ArraySize(this.markerXs) || this.markerCount >= ArraySize(this.markerYs)
                || this.markerCount >= ArraySize(this.markerIndexes)) {
            return false;
        }

        this.markerXs[this.markerCount] = fromX;
        this.markerYs[this.markerCount] = fromY;
        this.markerIndexes[this.markerCount] = fromRecordIndex;
        this.markerCount++;
        this.markerXsSorted = false;

        return true;
    }

    /**
     * 描画済みマーカーの数を返す。
     */
    int getCount() { return MathMin(this.markerCount, ArraySize(this.markerIndexes)); }

    /**
     * マーカーに対応する観測配列の添字を返す。範囲外は-1。
     */
    int getRecordIndex(const int fromIndex) {
        if (fromIndex < 0 || fromIndex >= this.getCount()) {
            return -1;
        }

        return this.markerIndexes[fromIndex];
    }

    /**
     * マーカーの横座標を返す。範囲外は-1。
     */
    int getX(const int fromIndex) {
        if (fromIndex < 0 || fromIndex >= this.markerCount) {
            return -1;
        }

        return this.markerXs[fromIndex];
    }

    /**
     * マーカーの縦座標を返す。範囲外は-1。
     */
    int getY(const int fromIndex) {
        if (fromIndex < 0 || fromIndex >= this.markerCount) {
            return -1;
        }

        return this.markerYs[fromIndex];
    }

    /**
     * 描画後に一度だけX座標順を確認し、マウス移動時の探索方法を決める。
     */
    void prepareMarkerSearch() {
        this.markerXsSorted = true;
        for (int i = 1; i < this.markerCount; i++) {
            if (this.markerXs[i] < this.markerXs[i - 1]) {
                this.markerXsSorted = false;
                return;
            }
        }
    }

    /**
     * 昇順のX座標から左右8px以内だけを距離判定する。順序が崩れた場合は全件確認する。
     * 同距離なら描画順の先頭を優先し、従来の正方形の判定範囲を維持する。
     *
     * @return 最も近い描画済み目印の添字。該当しなければ-1。
     */
    int findNearestMarker(const int fromX, const int fromY) {
        int startIndex = 0;
        if (this.markerXsSorted) {
            int endIndex = this.markerCount;
            while (startIndex < endIndex) {
                int middleIndex = startIndex + (endIndex - startIndex) / 2;
                if (this.markerXs[middleIndex] < fromX - 8) {
                    startIndex = middleIndex + 1;
                } else {
                    endIndex = middleIndex;
                }
            }
        }

        int nearestIndex = -1;
        int nearestDistance = 129;
        for (int i = startIndex; i < this.markerCount; i++) {
            if (this.markerXsSorted && this.markerXs[i] > fromX + 8) {
                break;
            }

            int distanceX = fromX - this.markerXs[i];
            int distanceY = fromY - this.markerYs[i];
            if (MathAbs(distanceX) > 8 || MathAbs(distanceY) > 8) {
                continue;
            }

            int distance = distanceX * distanceX + distanceY * distanceY;
            if (distance < nearestDistance) {
                nearestIndex = i;
                nearestDistance = distance;
            }
        }

        return nearestIndex;
    }

private:
    /** 描画済みマーカーの横座標。 */
    int markerXs[];

    /** 描画済みマーカーの縦座標。 */
    int markerYs[];

    /** 観測配列の添字。 */
    int markerIndexes[];

    /** 描画済みの有効件数。 */
    int markerCount;

    /** 横座標が昇順ならtrue。同じ座標も許可する。 */
    bool markerXsSorted;
};

#endif // MSTNG_DRAW_MARKER_HIT_INDEX_MQH
