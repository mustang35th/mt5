//+------------------------------------------------------------------+
//|                                     ElliotLabelPositionCache.mqh |
//+------------------------------------------------------------------+
#ifndef MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH
#define MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH

#include <Mstng\Draw\MarkerPositionCache.mqh>

/**
 * 基準点から指定ピクセルだけ上下に移動した価格。上下FITによる端の補正前に保持する。
 */
struct ElliotLabelOffset {
    /** 逆変換に成功した場合true。 */
    bool ready;

    /** 基準点からの上下移動量。 */
    int distance;

    /** 逆変換後の価格。 */
    double price;
};

/**
 * 同じチャートの波動ラベル座標を描画順に再利用する。
 * 表示範囲と基準点の照合は保存マーカーと共有し、追加領域は512点までに制限する。
 */
class ElliotLabelPositionCache {
public:
    /**
     * 初回の価格系列を未取得にする。
     */
    ElliotLabelPositionCache() {
        this.clear();
    }

    /**
     * 初期化・履歴再取得時に基準点を破棄する。逆変換は基準点が一致した場合だけ再利用する。
     */
    void clear() {
        this.points.clear();
        this.latestBar = 0;
        this.barCount = 0;
        this.nextIndex = 0;
    }

    /**
     * 新しい足・履歴本数の変化・表示条件の変更時は再計算に戻す。
     */
    void begin() {
        long width = 0;
        long height = 0;
        datetime latest = iTime(_Symbol, _Period, 0);
        int count = Bars(_Symbol, _Period);
        if (latest <= 0 || count <= 0
                || !ChartGetInteger(0, CHART_WIDTH_IN_PIXELS, 0, width) || width <= 0
                || !ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS, 0, height) || height <= 1) {
            this.clear();

            return;
        }

        this.points.prepare(0, (int)width, (int)height, ArraySize(this.offsets),
            this.latestBar == latest && this.barCount == count);
        this.latestBar = latest;
        this.barCount = count;
        this.nextIndex = 0;
    }

    /**
     * 同じ描画順・時刻・価格を照合する。変換失敗時は保存せず次回再試行する。
     */
    bool project(const datetime fromTime, const double fromPrice, int &fromX, int &fromY, int &fromIndex) {
        fromIndex = this.nextIndex++;
        if (fromIndex >= ArraySize(this.offsets)) {
            fromIndex = -1;

            return ChartTimePriceToXY(0, 0, fromTime, fromPrice, fromX, fromY);
        }

        if (this.points.get(fromIndex, fromTime, fromPrice, fromX, fromY)) {
            return true;
        }

        this.offsets[fromIndex].ready = false;
        if (!ChartTimePriceToXY(0, 0, fromTime, fromPrice, fromX, fromY)) {
            return false;
        }

        this.points.store(fromIndex, fromTime, fromPrice, fromX, fromY);

        return true;
    }

    /**
     * 基準点と移動量が一致した場合だけ逆変換を省略する。サブウィンドウの価格は保持しない。
     */
    bool offsetPrice(const int fromIndex, const int fromX, const int fromY, const int fromDistance,
            double &fromPrice) {
        bool tracked = fromIndex >= 0 && fromIndex < ArraySize(this.offsets);
        if (tracked && this.offsets[fromIndex].ready && this.offsets[fromIndex].distance == fromDistance) {
            fromPrice = this.offsets[fromIndex].price;

            return true;
        }

        int window = 0;
        datetime time = 0;
        if (!ChartXYToTimePrice(0, fromX, fromY + fromDistance, window, time, fromPrice)) {
            return false;
        }

        if (tracked && window == 0) {
            this.offsets[fromIndex].ready = true;
            this.offsets[fromIndex].distance = fromDistance;
            this.offsets[fromIndex].price = fromPrice;
        }

        return true;
    }

private:
    /** 表示条件と波動点ごとの時刻・価格・座標。 */
    MarkerPositionCache points;

    /** 基準点と同じ添字の逆変換結果。 */
    ElliotLabelOffset offsets[512];

    /** 前回描画時のチャート最新足。 */
    datetime latestBar;

    /** 前回描画時の価格系列の本数。 */
    int barCount;

    /** 今回の描画で次に照合する位置。 */
    int nextIndex;
};

#endif // MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH
