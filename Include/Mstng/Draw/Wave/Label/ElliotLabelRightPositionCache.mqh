//+------------------------------------------------------------------+
//|                                ElliotLabelRightPositionCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_LABEL_RIGHT_POSITION_CACHE_MQH
#define MSTNG_ELLIOT_LABEL_RIGHT_POSITION_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelConversionState.mqh>

/**
 * ラベル右端の再投影結果を表示範囲と価格系列が変わらない間だけ共有する。
 * 領域が満杯でも新しい位置は計算し、既存の成功結果を上書きしない。
 */
class ElliotLabelRightPositionCache {
public:
    /**
     * 前回の描画で取得した座標を破棄する。
     */
    void clear() {
        this.rightCount = 0;
        this.drawStart = 0;
        this.mainHeight = 0;
    }

    /**
     * 行をまたぐ共有はこの描画で検証したメイン窓内の座標に限定する。
     */
    void beginDraw(const int fromHeight) {
        this.drawStart = this.rightCount;
        this.mainHeight = fromHeight;
    }

    /**
     * 右端補正で同じ目標列・行から得た時刻と実測X座標を全時間足で使う。
     * 価格は縦位置だけに影響する。失敗・別窓・無効時刻は保存しない。
     * 表示条件が未確定の間は保存済みの位置を参照・更新しない。
     */
    bool resolve(const int fromX, const int fromY, const double fromPrice,
            const bool fromReady, ElliotLabelConversionState &fromConversion, datetime &toTime, int &toX) {
        bool interior = fromY > 0 && fromY < this.mainHeight - 1;
        int count = 0;
        if (fromReady) {
            count = this.rightCount;
        }

        for (int i = 0; i < count; i++) {
            if (this.rightTargets[i] == fromX && (this.rightRows[i] == fromY
                    || (interior && i >= this.drawStart && this.rightRows[i] > 0 && this.rightRows[i] < this.mainHeight - 1))) {
                toTime = this.rightTimes[i];
                toX = this.rightPositions[i];

                return true;
            }
        }

        if (fromConversion.shouldSkip(fromX, fromY)) {
            return false;
        }

        int window = 0;
        double ignoredPrice = 0.0;
        int ignoredY = 0;
        bool converted = DrawSyncTiming::inverse(0, fromX, fromY, window, toTime, ignoredPrice);
        fromConversion.recordInverse(converted, fromX, fromY);
        if (!converted || window != 0 || toTime <= 0) {
            return false;
        }

        // 異なる文字幅の補正先が同じ時刻に丸められた場合は、確認済みのX座標を使う。
        bool verified = false;
        for (int i = 0; i < count; i++) {
            if (this.rightTimes[i] == toTime && (this.rightRows[i] == fromY
                    || (interior && i >= this.drawStart && this.rightRows[i] > 0 && this.rightRows[i] < this.mainHeight - 1))) {
                toX = this.rightPositions[i];
                verified = true;
                break;
            }
        }

        if (!verified && !DrawSyncTiming::project(0, 0, toTime, fromPrice, toX, ignoredY)) {
            return false;
        }

        if (fromReady && this.rightCount < ArraySize(this.rightTargets)) {
            int index = this.rightCount++;
            this.rightTargets[index] = fromX;
            this.rightRows[index] = fromY;
            this.rightTimes[index] = toTime;
            this.rightPositions[index] = toX;
        }

        return true;
    }

private:
    /** 今回の描画で検証した先頭位置 */
    int drawStart;

    /** メイン窓の高さ */
    int mainHeight;

    /** 現在の表示範囲・価格系列で確認した右端補正の件数。 */
    int rightCount;

    /** 逆変換した目標列。 */
    int rightTargets[32];

    /** メイン窓の中央行。 */
    int rightRows[32];

    /** 逆変換で取得した時刻。 */
    datetime rightTimes[32];

    /** 再投影して確認した列。 */
    int rightPositions[32];
};

#endif // MSTNG_ELLIOT_LABEL_RIGHT_POSITION_CACHE_MQH
