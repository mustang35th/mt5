//+------------------------------------------------------------------+
//|                            DrawCurrencyStrengthRankGapLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_LAYOUT_MQH
#define MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_LAYOUT_MQH

#include <Controls\Rect.mqh>
#include <Mstng\Draw\Strength\RankGap\DrawCurrencyStrengthRankGapCoordinates.mqh>

/**
 * 変化点に配置した順位・差分ラベル1個の反映状態と占有位置。
 */
struct CurrencyStrengthRankGapLabelState {
    /** 固定設定まで完了した場合true。 */
    bool created;

    /** 位置・文字・説明まで反映済みの場合true。 */
    bool valuesReady;

    /** 正常に反映したサブ画面。 */
    int lastWindow;

    /** 反映済みの文字。 */
    string text;

    /** 反映済みの表示種別。0は基軸、1は決済、2は買い方向の差分、3は売り方向の差分。 */
    int lastPart;

    /** 反映済みの説明。 */
    string tooltip;

    /** 反映済みの左位置。 */
    int lastLeft;

    /** 反映済みの上位置。 */
    int lastTop;

    /** 今回の配置判定に使う左位置。 */
    int left;

    /** 今回の配置判定に使う上位置。 */
    int top;

    /** 今回の配置判定に使う文字の実測幅。 */
    int width;

    /** 今回の配置判定に使う文字の実測高さ。 */
    int height;
};

/**
 * 順位文字の配置領域と線分索引を管理し、チャートへの反映と独立して重なりを判定する。
 */
class DrawCurrencyStrengthRankGapLayout {
protected:
    /** 候補配列の確保に失敗した配置は次回再試行する。 */
    bool candidateStorageReady;

    /** 線と文字の距離。順位差1を1目盛りとする上下共通の値。 */
    double lineGapUnits;

    /** 所有ラベルの設定と今回の配置位置。 */
    CurrencyStrengthRankGapLabelState items[];

    /** 右上の3行、再読込ボタン、左上の見出しの順の占有矩形。 */
    CRect obstacles[5];

    /**
     * 線分索引だけを破棄する。
     */
    void clearSegments() {
        ArrayFree(this.segmentIndexes);
        ArrayFree(this.segmentLefts);
        ArrayFree(this.segmentRights);
        this.segmentCount = 0;
        this.segmentOrderValid = false;
    }

    /**
     * 候補となる文字の矩形が、表示中の見出し・パネルの項目と3pxの余白内で交わるか調べる。
     */
    bool overlapsObstacle(const int fromLeft, const int fromTop, const int fromWidth,
            const int fromHeight, const CRect &fromArea) {
        return fromArea.right > fromArea.left && fromArea.bottom > fromArea.top
            && fromLeft < fromArea.right + 3 && fromLeft + fromWidth + 3 > fromArea.left
            && fromTop < fromArea.bottom + 3 && fromTop + fromHeight + 3 > fromArea.top;
    }

    /**
     * 欠損を跨がない有効線分の横範囲を、配置開始時に一度だけ索引化する。
     */
    bool prepareSegmentIndex(const CurrencyStrengthRankGapLinePoint &fromPoints[]) {
        this.segmentCount = 0;
        this.segmentOrderValid = true;
        int capacity = MathMax(0, ArraySize(fromPoints) - 1);
        if (ArrayResize(this.segmentIndexes, capacity) != capacity
                || ArrayResize(this.segmentLefts, capacity) != capacity
                || ArrayResize(this.segmentRights, capacity) != capacity) {
            return false;
        }

        for (int i = 0; i < capacity; i++) {
            if (!fromPoints[i].valid || !fromPoints[i + 1].valid
                    || fromPoints[i].time <= fromPoints[i + 1].time) {
                continue;
            }

            int left = MathMin(fromPoints[i].left, fromPoints[i + 1].left);
            int right = MathMax(fromPoints[i].left, fromPoints[i + 1].left);
            int index = this.segmentCount;
            if (index > 0 && (left > this.segmentLefts[index - 1] || right > this.segmentRights[index - 1])) {
                this.segmentOrderValid = false;
            }

            this.segmentIndexes[index] = i;
            this.segmentLefts[index] = left;
            this.segmentRights[index] = right;
            this.segmentCount++;
        }

        return true;
    }

    /**
     * 文字幅と接する線分も含めた索引範囲を求める。座標順が不規則なら全範囲を返す。
     */
    void getSegmentRange(const int fromLeft, const int fromRight, int &toStart, int &toEnd) {
        toStart = 0;
        toEnd = this.segmentCount;
        if (!this.segmentOrderValid) {
            return;
        }

        int left = 0;
        int right = this.segmentCount;
        while (left < right) {
            int middle = left + (right - left) / 2;
            if (this.segmentLefts[middle] > fromRight) {
                left = middle + 1;
            } else {
                right = middle;
            }
        }

        toStart = left;
        right = this.segmentCount;
        while (left < right) {
            int middle = left + (right - left) / 2;
            if (this.segmentRights[middle] >= fromLeft) {
                left = middle + 1;
            } else {
                right = middle;
            }
        }

        toEnd = left;
    }

    /**
     * 横方向に3pxの余白を含めて重なる配置済み文字を、元の順序で一度だけ集める。
     * @return 候補件数。配列確保失敗時は-1。
     */
    int collectLabelCandidates(const int fromLeft, const int fromWidth, const int fromUsed, int &toIndexes[]) {
        if (ArrayResize(toIndexes, fromUsed) != fromUsed) {
            this.candidateStorageReady = false;

            return -1;
        }

        int count = 0;
        for (int i = 0; i < fromUsed; i++) {
            if (fromLeft < this.items[i].left + this.items[i].width + 3
                    && fromLeft + fromWidth + 3 > this.items[i].left) {
                toIndexes[count] = i;
                count++;
            }
        }

        return count;
    }

    /**
     * 文字幅にかかる線分だけを横方向で切り取り、その範囲の上下端を求める。
     * 欠損を跨いで接続せず、折り返し・同じ横座標の頂点も含める。
     */
    void findLineBounds(const CurrencyStrengthRankGapLinePoint &fromPoints[],
            const int fromLeft, const int fromRight, const int fromPointY,
            int &toTop, int &toBottom) {
        double top = fromPointY;
        double bottom = fromPointY;
        int start = 0;
        int end = 0;
        this.getSegmentRange(fromLeft, fromRight, start, end);
        for (int i = start; i < end; i++) {
            int index = this.segmentIndexes[i];
            double segmentTop = 0.0;
            double segmentBottom = 0.0;
            if (!this.getSegmentBounds(fromPoints[index], fromPoints[index + 1], fromLeft, fromRight,
                    segmentTop, segmentBottom)) {
                continue;
            }

            top = MathMin(top, segmentTop);
            bottom = MathMax(bottom, segmentBottom);
        }

        toTop = (int)MathFloor(top);
        toBottom = (int)MathCeil(bottom);
    }

    /**
     * 1線分のうち文字幅にかかる部分だけを切り出し、縦座標の範囲を返す。
     */
    bool getSegmentBounds(const CurrencyStrengthRankGapLinePoint &fromNewer,
            const CurrencyStrengthRankGapLinePoint &fromOlder, const int fromLeft,
            const int fromRight, double &toTop, double &toBottom) {
        if (!fromNewer.valid || !fromOlder.valid || fromNewer.time <= fromOlder.time) {
            return false;
        }

        int left = MathMax(fromLeft, MathMin(fromOlder.left, fromNewer.left));
        int right = MathMin(fromRight, MathMax(fromOlder.left, fromNewer.left));
        if (left > right) {
            return false;
        }

        double leftY = fromOlder.top;
        double rightY = fromNewer.top;
        if (fromNewer.left != fromOlder.left) {
            double slope = (double)(fromNewer.top - fromOlder.top) / (fromNewer.left - fromOlder.left);
            leftY = fromOlder.top + (left - fromOlder.left) * slope;
            rightY = fromOlder.top + (right - fromOlder.left) * slope;
        }

        toTop = MathMin(leftY, rightY);
        toBottom = MathMax(leftY, rightY);

        return true;
    }

    /**
     * 文字幅の塗り上端または下端から、既に配置した順位文字と重ならない最も近い位置を探す。
     * @param fromAbove 基軸順位を塗りの上側に置く場合true、決済順位を下側に置く場合false。
     * @param toTop 文字の上端のサブ画面内座標。
     * @return 指定側の画面内に文字が収まる場合true。
     */
    bool findRankTop(const int fromLeft, const int fromLineTop, const int fromLineBottom,
            const int fromZeroY, const int fromLabelWidth,
            const int fromLabelHeight, const int fromHeight,
            const double fromValueRange, const int fromUsed, const bool fromAbove, int &toTop) {
        if (this.lineGapUnits > fromValueRange) {
            return false;
        }

        // 縦軸の表示範囲に合わせて換算し、狭い画面でも文字高さの半分を空ける。
        double scaledGap = fromHeight * (this.lineGapUnits / fromValueRange);
        int lineGap = (int)MathCeil(MathMax(scaledGap, fromLabelHeight / 2.0));
        if (lineGap > fromHeight) {
            return false;
        }

        const int minimumTop = 4;
        int maximumTop = fromHeight - 4 - fromLabelHeight;
        int top = MathMax(minimumTop, MathMax(fromLineBottom, fromZeroY) + lineGap);
        if (fromAbove) {
            top = MathMin(maximumTop, MathMin(fromLineTop, fromZeroY) - lineGap - fromLabelHeight);
        }

        int labelIndexes[];
        int labelCount = this.collectLabelCandidates(fromLeft, fromLabelWidth, fromUsed, labelIndexes);
        if (labelCount < 0) {
            return false;
        }

        while (top >= minimumTop && top <= maximumTop) {
            int nextTop = top;
            for (int i = 0; i < ArraySize(this.obstacles); i++) {
                if (!this.overlapsObstacle(fromLeft, top, fromLabelWidth, fromLabelHeight, this.obstacles[i])) {
                    continue;
                }

                if (fromAbove) {
                    nextTop = MathMin(nextTop, this.obstacles[i].top - 3 - fromLabelHeight);
                } else {
                    nextTop = MathMax(nextTop, this.obstacles[i].bottom + 3);
                }
            }

            for (int i = 0; i < labelCount; i++) {
                int index = labelIndexes[i];
                if (!this.overlapsLabel(fromLeft, top, fromLabelWidth, fromLabelHeight, this.items[index])) {
                    continue;
                }

                if (fromAbove) {
                    nextTop = MathMin(nextTop, this.items[index].top - 3 - fromLabelHeight);
                } else {
                    nextTop = MathMax(nextTop, this.items[index].top + this.items[index].height + 3);
                }
            }

            if (nextTop == top) {
                toTop = top;

                return true;
            }

            top = nextTop;
        }

        return false;
    }

    /**
     * 順位の組の右側を優先し、置けなければ左側で線に近い空き位置を探す。
     * 縦位置は変化点の高さ・線の上下・その近傍を候補とする。
     */
    bool findGapPosition(const CurrencyStrengthRankGapLinePoint &fromPoints[], const int fromPointY,
            const int fromBaseIndex, const int fromLabelWidth, const int fromLabelHeight,
            const int fromWidth, const int fromHeight, const double fromValueRange,
            const int fromUsed, int &toLeft, int &toTop) {
        if (this.lineGapUnits > fromValueRange || fromWidth < fromLabelWidth + 8) {
            return false;
        }

        double scaledGap = fromHeight * (this.lineGapUnits / fromValueRange);
        int lineGap = (int)MathCeil(MathMax(scaledGap, fromLabelHeight / 2.0));
        int textGap = (int)MathCeil(fromLabelHeight / 2.0);
        const int minimumTop = 4;
        int maximumTop = fromHeight - 4 - fromLabelHeight;
        if (maximumTop < minimumTop) {
            return false;
        }

        for (int i = 0; i < 2; i++) {
            int left = MathMax(this.items[fromBaseIndex].left + this.items[fromBaseIndex].width,
                this.items[fromBaseIndex + 1].left + this.items[fromBaseIndex + 1].width) + textGap;
            if (i == 1) {
                left = MathMin(this.items[fromBaseIndex].left, this.items[fromBaseIndex + 1].left)
                    - textGap - fromLabelWidth;
            }

            if (left < 4 || left + fromLabelWidth > fromWidth - 4) {
                continue;
            }

            int lineTop = fromPointY;
            int lineBottom = fromPointY;
            this.findLineBounds(fromPoints, left - 2, left + fromLabelWidth + 2,
                fromPointY, lineTop, lineBottom);
            int centerTop = MathMax(minimumTop, MathMin(maximumTop, fromPointY - fromLabelHeight / 2));
            int tops[11];
            tops[0] = centerTop;
            tops[1] = lineTop - lineGap - fromLabelHeight;
            tops[2] = lineBottom + lineGap;
            for (int j = 0; j < 4; j++) {
                int distance = (j + 1) * (fromLabelHeight + 4);
                tops[3 + j * 2] = centerTop - distance;
                tops[4 + j * 2] = centerTop + distance;
            }

            int labelIndexes[];
            int labelCount = this.collectLabelCandidates(left, fromLabelWidth, fromUsed, labelIndexes);
            if (labelCount < 0) {
                return false;
            }

            int bestDistance = fromHeight + 1;
            for (int j = 0; j < ArraySize(tops); j++) {
                int top = MathMax(minimumTop, MathMin(maximumTop, tops[j]));
                int distance = MathAbs(top - centerTop);
                if (distance >= bestDistance || !this.isTopFree(fromPoints, left, top,
                        fromLabelWidth, fromLabelHeight, lineGap, labelIndexes, labelCount)) {
                    continue;
                }

                bestDistance = distance;
                toLeft = left;
                toTop = top;
            }

            if (bestDistance <= fromHeight) {
                return true;
            }
        }

        return false;
    }

    /**
     * 文字の実矩形と余白が既存文字や有効線分に重ならないか調べる。
     */
    bool isTopFree(const CurrencyStrengthRankGapLinePoint &fromPoints[], const int fromLeft,
            const int fromTop, const int fromWidth, const int fromHeight,
            const int fromLineGap, const int &fromLabelIndexes[], const int fromLabelCount) {
        for (int i = 0; i < ArraySize(this.obstacles); i++) {
            if (this.overlapsObstacle(fromLeft, fromTop, fromWidth, fromHeight, this.obstacles[i])) {
                return false;
            }
        }

        for (int i = 0; i < fromLabelCount; i++) {
            if (this.overlapsLabel(fromLeft, fromTop, fromWidth, fromHeight, this.items[fromLabelIndexes[i]])) {
                return false;
            }
        }

        int start = 0;
        int end = 0;
        this.getSegmentRange(fromLeft - 2, fromLeft + fromWidth + 2, start, end);
        for (int i = start; i < end; i++) {
            int index = this.segmentIndexes[i];
            double segmentTop = 0.0;
            double segmentBottom = 0.0;
            if (this.getSegmentBounds(fromPoints[index], fromPoints[index + 1], fromLeft - 2,
                    fromLeft + fromWidth + 2, segmentTop, segmentBottom)
                    && segmentBottom > fromTop - fromLineGap
                    && segmentTop < fromTop + fromHeight + fromLineGap) {
                return false;
            }
        }

        return true;
    }

    /**
     * 配置済み文字の矩形と3pxの余白が重なるか判定する。
     */
    bool overlapsLabel(const int fromLeft, const int fromTop, const int fromWidth,
            const int fromHeight, const CurrencyStrengthRankGapLabelState &fromItem) {
        return fromLeft < fromItem.left + fromItem.width + 3 && fromLeft + fromWidth + 3 > fromItem.left
            && fromTop < fromItem.top + fromItem.height + 3 && fromTop + fromHeight + 3 > fromItem.top;
    }

private:
    /** 今回の配置で参照する有効線分の元配列位置。 */
    int segmentIndexes[];

    /** 有効線分の左端。通常は新しい足から古い足へ非増加順。 */
    int segmentLefts[];

    /** 有効線分の右端。 */
    int segmentRights[];

    /** 有効線分の件数。 */
    int segmentCount;

    /** 左右端がともに非増加順で二分探索できる場合true。 */
    bool segmentOrderValid;
};

#endif // MSTNG_DRAW_CURRENCY_STRENGTH_RANK_GAP_LAYOUT_MQH
