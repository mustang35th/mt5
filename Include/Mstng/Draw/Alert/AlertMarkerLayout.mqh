//+------------------------------------------------------------------+
//|                                            AlertMarkerLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ALERT_MARKER_LAYOUT_MQH
#define MSTNG_ALERT_MARKER_LAYOUT_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>

/**
 * 保存ラベルの表示範囲と配置済み領域を管理する。
 */
class AlertMarkerLayout {
public:
    /**
     * 今回の表示領域を設定し、パネルを先に確保する。
     */
    void begin(const long fromChartId, const int fromHeight, const string fromPrefix) {
        this.chartId = fromChartId;
        this.layoutHeight = fromHeight;
        ArrayFree(this.occupied);
        this.reservePanel(fromPrefix + "Wave-Panel");
        this.reservePanel(fromPrefix + "Ui-Background");
    }

    /**
     * パネルの予約がない場合に前回配置の再利用を許可する。
     */
    bool isEmpty() const {
        return ArrayRange(this.occupied, 0) == 0;
    }

    /**
     * 重なりの少ない位置を決め、後続ラベルのために領域を確保する。
     */
    int place(const int fromX, const int fromY, const int fromWidth, const int fromHeight) {
        int textY = this.resolveLabelY(fromX, fromY, fromWidth, fromHeight);
        this.reserve(fromX, textY, fromWidth, fromHeight);

        return textY;
    }

    /**
     * メイン窓の左右端に1本分の余白を持たせる。逆変換失敗時は従来の座標判定に任せる。
     */
    bool visibleLabelTimes(const int fromWidth, const int fromSeconds, datetime &leftTime, datetime &rightTime) {
        int subWindow = 0;
        double price = 0.0;
        if (!DrawSyncTiming::inverse(this.chartId, 0, 1, subWindow, leftTime, price)
                || subWindow != 0 || leftTime <= 0
                || !DrawSyncTiming::inverse(this.chartId, fromWidth - 1, 1, subWindow, rightTime, price)
                || subWindow != 0 || rightTime <= leftTime) {
            return false;
        }

        leftTime -= fromSeconds;
        rightTime += fromSeconds;

        return true;
    }

private:
    /** 表示先チャート。 */
    long chartId;

    /** 表示領域の高さ。 */
    int layoutHeight;

    /** 配置済み領域の左・上・幅・高さ。 */
    int occupied[][4];

    /**
     * 元の位置から上下交互に空きを探す。配置できなければ元の位置を使う。
     */
    int resolveLabelY(const int textX, const int initialY, const int width, const int height) {
        int steps = this.layoutHeight / height + 1;
        for (int j = 0; j < steps * 2; j++) {
            int offset = ((j + 1) / 2) * height;
            if (j % 2 == 1) {
                offset = -offset;
            }

            int candidateY = initialY + offset;
            if (candidateY < 4 || candidateY + height > this.layoutHeight - 4) {
                continue;
            }

            if (!this.overlaps(textX, candidateY, width, height)) {
                return candidateY;
            }
        }

        return initialY;
    }

    /**
     * パネルと既存ラベルの占有領域を追加する。
     */
    void reserve(const int fromX, const int fromY, const int fromWidth, const int fromHeight) {
        int count = ArrayRange(this.occupied, 0);
        if (ArrayResize(this.occupied, count + 1, 128) < 0) {
            return;
        }

        this.occupied[count][0] = fromX;
        this.occupied[count][1] = fromY;
        this.occupied[count][2] = fromWidth;
        this.occupied[count][3] = fromHeight;
    }

    /**
     * 保存情報と操作欄をラベル配置から除外する。
     */
    void reservePanel(const string fromName) {
        if (DrawSyncTiming::findObject(this.chartId, fromName) < 0) {
            return;
        }

        this.reserve((int)DrawSyncTiming::objectInteger(this.chartId, fromName, OBJPROP_XDISTANCE),
            (int)DrawSyncTiming::objectInteger(this.chartId, fromName, OBJPROP_YDISTANCE),
            (int)DrawSyncTiming::objectInteger(this.chartId, fromName, OBJPROP_XSIZE),
            (int)DrawSyncTiming::objectInteger(this.chartId, fromName, OBJPROP_YSIZE));
    }

    /**
     * 確保済みの領域との重なりを調べる。
     */
    bool overlaps(const int fromX, const int fromY, const int fromWidth, const int fromHeight) {
        for (int i = 0; i < ArrayRange(this.occupied, 0); i++) {
            if (fromX < this.occupied[i][0] + this.occupied[i][2]
                    && fromX + fromWidth > this.occupied[i][0]
                    && fromY < this.occupied[i][1] + this.occupied[i][3]
                    && fromY + fromHeight > this.occupied[i][1]) {
                return true;
            }
        }

        return false;
    }
};

#endif // MSTNG_ALERT_MARKER_LAYOUT_MQH
