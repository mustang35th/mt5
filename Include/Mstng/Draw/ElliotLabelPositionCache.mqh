//+------------------------------------------------------------------+
//|                                     ElliotLabelPositionCache.mqh |
//+------------------------------------------------------------------+
#ifndef MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH
#define MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH

#include <Mstng\Draw\DrawChartViewCache.mqh>
#include <Mstng\Draw\MarkerPositionCache.mqh>
#include <Mstng\Draw\WaveDrawTiming.mqh>

/**
 * 基準点から指定ピクセルだけ上下に移動した価格。上下FITによる端の補正前に保持する。
 */
struct ElliotLabelOffset {
    /** 基準点の参照元時間足。 */
    ENUM_TIMEFRAMES timeFrame;

    /** 今回の描画で参照した基準点だけ次回に引き継ぐ。 */
    bool used;

    /** 同じ時刻の候補または空き領域の次の添字。末尾は-1。 */
    int next;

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
        this.scaleMatches = -1;
        this.chartWidth = 0;
        this.chartHeight = 0;
        this.latestBar = 0;
        this.barCount = 0;
        this.nextIndex = 0;
        this.firstFree = -1;
        ArrayInitialize(this.heads, -1);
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
        this.preparePriceScale();
        ArrayInitialize(this.rowKeys, -1);
        this.latestBar = latest;
        this.barCount = count;
        this.rebuildIndex();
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
        int bucket = (int)((long)fromTime % ArraySize(this.heads));
        for (int i = this.heads[bucket]; i >= 0; i = this.offsets[i].next) {
            if (!this.points.get(i, fromTime, fromPrice, fromX, fromY)) {
                continue;
            }

            // 別の時間足で座標が見つかっても、自分の上下移動量を持つ候補を優先する。
            if (this.offsets[i].timeFrame != fromTimeFrame) {
                hasCoordinates = true;
                continue;
            }

            this.offsets[i].used = true;
            fromIndex = i;

            return true;
        }

        if (!hasCoordinates && !this.projectPoint(fromTime, fromPrice, fromX, fromY)) {
            return false;
        }

        if (this.firstFree >= 0) {
            fromIndex = this.firstFree;
            this.firstFree = this.offsets[fromIndex].next;
        } else if (this.nextIndex < ArraySize(this.offsets)) {
            fromIndex = this.nextIndex++;
        } else {
            return true;
        }

        this.points.store(fromIndex, fromTime, fromPrice, fromX, fromY);
        this.offsets[fromIndex].timeFrame = fromTimeFrame;
        this.offsets[fromIndex].used = true;
        this.offsets[fromIndex].ready = false;
        this.offsets[fromIndex].next = this.heads[bucket];
        this.heads[bucket] = fromIndex;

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
        } else if (slot >= 0 && this.calculateRowPrice(targetY, fromPrice)) {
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
                    this.scaleMatches = -1;
                }

                return converted;
            }

            if (slot >= 0) {
                this.verifyRowPrice(targetY, fromPrice);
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

    /** 基準点と同じ添字の逆変換結果。 */
    ElliotLabelOffset offsets[512];

    /** 描画開始時のメインチャート幅。 */
    int chartWidth;

    /** 描画開始時のメインチャート高さ。 */
    int chartHeight;

    /** 今回の描画で逆変換した縦座標。衝突時は実際の座標で照合する。 */
    int rowKeys[512];

    /** 縦座標に対応する上下FIT適用前の価格。 */
    double rowPrices[512];

    /** 今回の描画で換算価格がMT5と一致した行数。-1は計算を無効にする。 */
    int scaleMatches;

    /** 照合した最上行。 */
    int firstRow;

    /** 照合した最下行。 */
    int lastRow;

    /** 表示価格の上限。 */
    double topPrice;

    /** メイン窓の1ピクセル分の価格。 */
    double rowStep;

    /** 前回描画時のチャート最新足。 */
    datetime latestBar;

    /** 前回描画時の価格系列の本数。 */
    int barCount;

    /** 時刻から候補を探す索引。各時間足の秒数と共通因数を持たない素数で分散する。 */
    int heads[521];

    /** 前回未使用または表示条件変更で無効になった空き領域の先頭。 */
    int firstFree;

    /** 未割当領域の先頭。 */
    int nextIndex;

    /**
     * 描画ごとに照合をやり直す。位置計算用に取得済みの価格範囲だけを使う。
     */
    void preparePriceScale() {
        this.scaleMatches = -1;
        double minimum = 0.0;
        double maximum = 0.0;
        if (_Digits > 8 || _Point <= 0.0 || !this.points.getPriceRange(minimum, maximum)
                || !MathIsValidNumber(minimum) || !MathIsValidNumber(maximum) || maximum <= minimum) {
            return;
        }

        // 上端を0、下限価格を高さとした換算式を、この描画の実測値で照合する。
        this.topPrice = maximum;
        this.rowStep = (maximum - minimum) / this.chartHeight;
        this.firstRow = this.chartHeight;
        this.lastRow = -1;
        this.scaleMatches = 0;
    }

    /**
     * 通常の逆変換結果で照合する。1行でも不一致ならその描画中はMT5を使う。
     */
    void verifyRowPrice(const int fromRow, const double fromPrice) {
        if (this.scaleMatches < 0) {
            return;
        }

        double expected = NormalizeDouble(this.topPrice - fromRow * this.rowStep, _Digits);
        if (expected != fromPrice) {
            this.scaleMatches = -1;
            return;
        }

        // 行キャッシュの衝突で同じ端点を再取得しても、3行目には数えない。
        if (fromRow == this.firstRow || fromRow == this.lastRow) {
            return;
        }

        this.firstRow = MathMin(this.firstRow, fromRow);
        this.lastRow = MathMax(this.lastRow, fromRow);
        this.scaleMatches++;
    }

    /**
     * 高さの4分の1以上にまたがる3行以上で一致した場合だけ上下FIT前の価格を計算する。
     * 丸めの境界では演算順による1ポイントの差を避けるためMT5へ戻す。
     */
    bool calculateRowPrice(const int fromRow, double &fromPrice) {
        if (this.scaleMatches < 3 || fromRow < this.firstRow || fromRow > this.lastRow
                || (this.lastRow - this.firstRow) * 4 < this.chartHeight) {
            return false;
        }

        double price = this.topPrice - fromRow * this.rowStep;
        double rounded = NormalizeDouble(price, _Digits);
        if (MathAbs(price - rounded) >= _Point * 0.499999) {
            return false;
        }

        fromPrice = rounded;

        return true;
    }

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

    /**
     * 前回使用した有効な点だけを索引へ戻す。未使用の位置は新しい波動点に割り当てる。
     */
    void rebuildIndex() {
        ArrayInitialize(this.heads, -1);
        this.firstFree = -1;
        for (int i = this.nextIndex - 1; i >= 0; i--) {
            datetime barTime = this.points.getBarTime(i);
            if (barTime > 0 && this.offsets[i].used) {
                int bucket = (int)((long)barTime % ArraySize(this.heads));
                this.offsets[i].next = this.heads[bucket];
                this.heads[bucket] = i;
            } else {
                this.offsets[i].next = this.firstFree;
                this.firstFree = i;
            }

            this.offsets[i].used = false;
        }
    }
};

#endif // MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH
