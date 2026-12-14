//+------------------------------------------------------------------+
//|                                     ElliotLabelPositionCache.mqh |
//+------------------------------------------------------------------+
#ifndef MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH
#define MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH

#include <Mstng\Draw\DrawChartViewCache.mqh>
#include <Mstng\Draw\ElliotLabelPositionIndex.mqh>
#include <Mstng\Draw\ElliotLabelPriceScale.mqh>
#include <Mstng\Draw\MarkerPositionCache.mqh>
#include <Mstng\Draw\WaveDrawTiming.mqh>

/**
 * 基準点から指定ピクセルだけ上下に移動した価格。上下FITによる端の補正前に保持する。
 */
struct ElliotLabelOffset {
    /** 基準点の参照元時間足。 */
    ENUM_TIMEFRAMES timeFrame;

    /** 逆変換に成功した場合true。 */
    bool ready;

    /** 基準点からの上下移動量。 */
    int distance;

    /** 逆変換後の価格。 */
    double price;
};

/**
 * 同じチャートの波動点は時刻・価格で座標を共有し、上下移動後の価格は時間足別に保持する。
 * 表示範囲と基準点の照合は保存マーカーと共有し、追加領域は512点までに制限する。
 */
class ElliotLabelPositionCache {
public:
    /**
     * 初回の価格系列を未取得にする。
     */
    ElliotLabelPositionCache() {
        this.timing = NULL;
        this.clear();
    }

    /**
     * 初期化・履歴再取得時に基準点を破棄する。逆変換は基準点が一致した場合だけ再利用する。
     */
    void clear() {
        this.conversionFailed = true;
        this.points.clear();
        this.priceScale.disable();
        this.chartWidth = 0;
        this.chartHeight = 0;
        this.latestBar = 0;
        this.barCount = 0;
        this.positionIndex.reset();
    }

    /**
     * 新しい足・履歴本数の変化・表示条件の変更時は再計算に戻す。
     */
    void begin(WaveDrawTiming *fromTiming = NULL) {
        this.timing = fromTiming;
        long width = 0;
        long height = 0;
        datetime latest = DrawChartViewCache::barTime(_Symbol, _Period, 0);
        int count = DrawChartViewCache::barCount(_Symbol, _Period);
        if (latest <= 0 || count <= 0
                || !DrawChartViewCache::getInteger(0, CHART_WIDTH_IN_PIXELS, 0, width) || width <= 0
                || !DrawChartViewCache::getInteger(0, CHART_HEIGHT_IN_PIXELS, 0, height) || height <= 1) {
            this.clear();

            return;
        }

        this.points.prepare(0, (int)width, (int)height, ArraySize(this.offsets),
            this.latestBar == latest && this.barCount == count);
        this.chartWidth = (int)width;
        this.chartHeight = (int)height;
        this.priceScale.preparePriceScale(this.points, this.chartHeight);
        ArrayInitialize(this.rowKeys, -1);
        this.latestBar = latest;
        this.barCount = count;
        this.positionIndex.rebuildIndex(this.points);
        this.conversionFailed = false;
    }

    /**
     * 時間足単位の描画要求に使う表示範囲・価格系列を返す。取得失敗時は再利用しない。
     */
    string getFrameView() {
        string key = this.points.getProjectionKey();
        if (key == "" || this.latestBar <= 0 || this.barCount <= 0) {
            return "";
        }

        return key + StringFormat("/%I64d/%d", (long)this.latestBar, this.barCount);
    }

    /**
     * 変換の失敗や別ウィンドウの価格を含む描画結果は次回再計算する。
     */
    bool hasConversionFailure() const { return this.conversionFailed; }

    /**
     * 同じ時刻・価格の基準点を探し、同じ時間足なら逆変換結果も再利用する。
     * 変換失敗時は登録せず、空きがない場合も既存の候補を上書きしない。
     */
    bool project(const datetime fromTime, const double fromPrice, int &fromX, int &fromY, int &fromIndex,
            const ENUM_TIMEFRAMES fromTimeFrame = PERIOD_CURRENT) {
        fromIndex = -1;
        if (fromTime <= 0) {
            return this.projectPoint(fromTime, fromPrice, fromX, fromY);
        }

        bool hasCoordinates = false;
        for (int i = this.positionIndex.first(fromTime); i >= 0; i = this.positionIndex.nextCandidate(i)) {
            if (!this.points.get(i, fromTime, fromPrice, fromX, fromY)) {
                continue;
            }

            // 別の時間足で座標が見つかっても、自分の上下移動量を持つ候補を優先する。
            if (this.offsets[i].timeFrame != fromTimeFrame) {
                hasCoordinates = true;
                continue;
            }

            this.positionIndex.markUsed(i);
            fromIndex = i;

            return true;
        }

        if (!hasCoordinates && !this.projectPoint(fromTime, fromPrice, fromX, fromY)) {
            return false;
        }

        fromIndex = this.positionIndex.allocate(fromTime);
        if (fromIndex < 0) {
            return true;
        }

        this.points.store(fromIndex, fromTime, fromPrice, fromX, fromY);
        this.offsets[fromIndex].timeFrame = fromTimeFrame;
        this.offsets[fromIndex].ready = false;

        return true;
    }

    /**
     * 各時間足の上下FITと逆変換失敗時の換算で同じ表示範囲を使う。
     */
    bool getPriceRange(long &fromHeight, double &fromMinimum, double &fromMaximum) {
        if (this.chartHeight <= 1 || !this.points.getPriceRange(fromMinimum, fromMaximum)) {
            return false;
        }

        fromHeight = this.chartHeight;

        return true;
    }

    /**
     * 前回と同じ基準点・移動量、または今回の描画で取得済みのメインチャート内の同じ行を再利用する。
     * 照合済みの行に挟まれた範囲では価格を計算し、画面外とサブウィンドウの価格は別の波動点と共有しない。
     */
    bool offsetPrice(const int fromIndex, const int fromX, const int fromY, const int fromDistance,
            double &fromPrice) {
        bool tracked = fromIndex >= 0 && fromIndex < ArraySize(this.offsets);
        if (tracked && this.offsets[fromIndex].ready && this.offsets[fromIndex].distance == fromDistance) {
            fromPrice = this.offsets[fromIndex].price;

            return true;
        }

        int targetY = fromY + fromDistance;
        int slot = -1;
        if (fromX >= 0 && fromX < this.chartWidth && targetY >= 0 && targetY < this.chartHeight) {
            slot = targetY % ArraySize(this.rowKeys);
        }

        if (slot >= 0 && this.rowKeys[slot] == targetY) {
            fromPrice = this.rowPrices[slot];
        } else if (slot >= 0 && this.priceScale.calculateRowPrice(targetY, fromPrice)) {
            this.rowKeys[slot] = targetY;
            this.rowPrices[slot] = fromPrice;
        } else {
            int window = 0;
            datetime time = 0;
            ulong started = WaveDrawTiming::startConversion(this.timing);
            bool converted = ChartXYToTimePrice(0, fromX, targetY, window, time, fromPrice);
            WaveDrawTiming::finishConversion(this.timing, started, true);
            if (!converted || window != 0) {
                this.conversionFailed = true;
                if (slot >= 0) {
                    this.priceScale.disable();
                }

                return converted;
            }

            if (slot >= 0) {
                this.priceScale.verifyRowPrice(targetY, fromPrice);
                this.rowKeys[slot] = targetY;
                this.rowPrices[slot] = fromPrice;
            }
        }

        if (tracked) {
            this.offsets[fromIndex].ready = true;
            this.offsets[fromIndex].distance = fromDistance;
            this.offsets[fromIndex].price = fromPrice;
        }

        return true;
    }

private:
    /** 今回の描画中に座標を確定できなかった場合true。 */
    bool conversionFailed;

    /** 描画ごとに渡される計測先。テスターなど計測無効時はNULL。 */
    WaveDrawTiming *timing;

    /** 表示条件と波動点ごとの時刻・価格・座標。 */
    MarkerPositionCache points;

    /** 時刻別の候補検索と空き領域の管理。 */
    ElliotLabelPositionIndex positionIndex;

    /** メイン窓の表示価格と逆変換の照合状態。 */
    ElliotLabelPriceScale priceScale;

    /** 基準点と同じ添字の逆変換結果。 */
    ElliotLabelOffset offsets[ELLIOT_LABEL_POSITION_CAPACITY];

    /** 描画開始時のメインチャート幅。 */
    int chartWidth;

    /** 描画開始時のメインチャート高さ。 */
    int chartHeight;

    /** 今回の描画で逆変換した縦座標。衝突時は実際の座標で照合する。 */
    int rowKeys[512];

    /** 縦座標に対応する上下FIT適用前の価格。 */
    double rowPrices[512];

    /** 前回描画時のチャート最新足。 */
    datetime latestBar;

    /** 前回描画時の価格系列の本数。 */
    int barCount;

    /**
     * キャッシュ検索を含めず、基準点の座標変換だけを計測する。
     */
    bool projectPoint(const datetime fromTime, const double fromPrice, int &fromX, int &fromY) {
        ulong started = WaveDrawTiming::startConversion(this.timing);
        bool converted = ChartTimePriceToXY(0, 0, fromTime, fromPrice, fromX, fromY);
        WaveDrawTiming::finishConversion(this.timing, started, false);
        if (!converted) {
            this.conversionFailed = true;
        }

        return converted;
    }
};

#endif // MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH
