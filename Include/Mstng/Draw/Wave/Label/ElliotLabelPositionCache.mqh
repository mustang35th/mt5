//+------------------------------------------------------------------+
//|                                     ElliotLabelPositionCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH
#define MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Observation\MarkerPositionCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelPositionIndex.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelPriceScale.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelRightPositionCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelRowPriceCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelViewDiagnostics.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>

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
     * 初期化・履歴再取得時に基準点と行価格の引き継ぎを無効にする。
     */
    void clear() {
        this.conversionFailed = true;
        this.failedAttempts = 0;
        this.rightCache.clear();
        this.points.clear();
        this.priceScale.disable();
        this.rows.clear();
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
        this.rightCache.clear();
        this.timing = fromTiming;
        this.failedAttempts = 0;
        if (this.timing != NULL) {
            this.timing.labelCache.active = true;
        }

        long width = 0;
        long height = 0;
        datetime latest = DrawChartViewCache::barTime(_Symbol, _Period, 0);
        int count = DrawChartViewCache::barCount(_Symbol, _Period);
        if (latest <= 0 || count <= 0
                || !DrawChartViewCache::getInteger(0, CHART_WIDTH_IN_PIXELS, 0, width) || width <= 0
                || !DrawChartViewCache::getInteger(0, CHART_HEIGHT_IN_PIXELS, 0, height) || height <= 1) {
            if (this.timing != NULL) {
                this.timing.labelCache.invalid = 1;
            }

            this.clear();

            return;
        }

        ElliotLabelViewDiagnostics diagnostics;
        if (this.timing != NULL) {
            diagnostics.capture(this.points, this.latestBar, this.barCount);
        }

        this.points.prepare(0, (int)width, (int)height, ArraySize(this.offsets),
            this.latestBar == latest && this.barCount == count);
        if (this.timing != NULL) {
            diagnostics.recordViewChange(this.points, latest, count, this.timing);
        }

        this.chartWidth = (int)width;
        this.chartHeight = (int)height;
        bool sameScale = this.priceScale.preparePriceScale(this.points, this.chartHeight);
        this.rows.begin(sameScale);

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
     * 画面自体が未取得なら全足を再試行し、個別の変換失敗は該当の時間足に限定する。
     */
    void beginFrame() {
        this.conversionFailed = this.chartWidth <= 0 || this.chartHeight <= 1;
    }

    /**
     * 時間足単位でラベルを再利用した場合も、座標と上下移動後の価格を次回に残す。
     */
    void retainFrame(const ENUM_TIMEFRAMES fromTimeFrame) {
        this.positionIndex.retainFrame(fromTimeFrame, this.offsets);
    }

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
        int sharedOffset = -1;
        for (int i = this.positionIndex.first(fromTime); i >= 0; i = this.positionIndex.nextCandidate(i)) {
            if (!this.points.get(i, fromTime, fromPrice, fromX, fromY)) {
                continue;
            }

            // 別の時間足で座標が見つかっても、自分の上下移動量を持つ候補を優先する。
            if (this.offsets[i].timeFrame != fromTimeFrame) {
                hasCoordinates = true;
                if (this.offsets[i].ready) {
                    sharedOffset = i;
                }

                continue;
            }

            if (this.timing != NULL) {
                this.timing.labelCache.pointHits++;
            }

            this.positionIndex.markUsed(i);
            fromIndex = i;

            return true;
        }

        if (!hasCoordinates && !this.projectPoint(fromTime, fromPrice, fromX, fromY)) {
            return false;
        }

        if (this.timing != NULL && hasCoordinates) {
            this.timing.labelCache.pointHits++;
        }

        fromIndex = this.positionIndex.allocate(fromTime);
        if (fromIndex < 0) {
            if (this.timing != NULL) {
                this.timing.labelCache.full++;
            }

            return true;
        }

        this.points.store(fromIndex, fromTime, fromPrice, fromX, fromY);
        // 画面外も含め同じ実測点に限り、別時間足の成功値を複製する。
        // 移動量が異なる場合はtryOffsetPriceで不一致となり、個別に価格を求める。
        if (sharedOffset >= 0) {
            this.offsets[fromIndex] = this.offsets[sharedOffset];
        } else {
            this.offsets[fromIndex].ready = false;
        }

        this.offsets[fromIndex].timeFrame = fromTimeFrame;

        return true;
    }

    /**
     * 同一描画内の右端補正で、同じ目標列から得た時刻と実測X座標を全時間足で使う。
     * 価格は縦位置だけに影響する。失敗・別窓・無効時刻は保存しない。
     */
    bool resolveRightPosition(const int fromX, const int fromY, const double fromPrice,
            datetime &toTime, int &toX) {
        if (!this.rightCache.resolve(fromX, fromY, fromPrice, toTime, toX)) {
            this.conversionFailed = true;

            return false;
        }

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
     * 前回と同じ基準点・移動量、またはメインチャート内の同じ行の価格を再利用する。
     * 直前の描画で使ったMT5実測行は、今回も3行以上を照合してから参照する。
     * 照合済みの行に挟まれた範囲では価格を計算し、画面外とサブウィンドウの価格は別の波動点と共有しない。
     */
    bool offsetPrice(const int fromIndex, const int fromX, const int fromY, const int fromDistance,
            double &fromPrice) {
        bool tracked = fromIndex >= 0 && fromIndex < ArraySize(this.offsets);
        if (tracked && this.tryOffsetPrice(fromIndex, fromDistance, fromPrice)) {
            return true;
        }

        int targetY = fromY + fromDistance;
        int slot = -1;
        if (fromX >= 0 && fromX < this.chartWidth && targetY >= 0 && targetY < this.chartHeight) {
            slot = this.rows.slotFor(targetY);
        }

        bool reused = slot >= 0 && this.rows.tryRowPrice(slot, targetY, this.priceScale, this.timing, fromPrice);
        if (!reused && !this.tryCalculatedPrice(slot, targetY, fromPrice)) {
            bool cacheable = false;
            bool converted = this.convertOffsetPrice(slot, fromX, targetY, fromPrice, cacheable);
            if (!cacheable) {
                return converted;
            }
        }

        if (tracked) {
            this.storeOffsetPrice(fromIndex, fromDistance, fromPrice);
        }

        return true;
    }

private:
    /** 同じ描画内で使用するラベル右端補正の実測結果。 */
    ElliotLabelRightPositionCache rightCache;

    /** 今回の描画中に座標を確定できなかった場合true。 */
    bool conversionFailed;

    /** 同一描画内で逆変換に失敗したX座標。 */
    int failedX;

    /** 同一描画内で逆変換に失敗したY座標。 */
    int failedY;

    /** 同一座標での連続失敗回数。次の描画では再試行する。 */
    int failedAttempts;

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

    /** メイン窓の行ごとの価格と描画世代。 */
    ElliotLabelRowPriceCache rows;

    /** 前回描画時のチャート最新足。 */
    datetime latestBar;

    /** 前回描画時の価格系列の本数。 */
    int barCount;

    /**
     * 同じ基準点と移動量で取得済みの価格を返す。
     */
    bool tryOffsetPrice(const int fromIndex, const int fromDistance, double &fromPrice) {
        if (!this.offsets[fromIndex].ready || this.offsets[fromIndex].distance != fromDistance) {
            return false;
        }

        if (this.timing != NULL) {
            this.timing.labelCache.offsetHits++;
        }

        fromPrice = this.offsets[fromIndex].price;

        return true;
    }

    /**
     * 画面内の照合済み範囲だけを補間し、今回限りの行価格として保存する。
     */
    bool tryCalculatedPrice(const int fromSlot, const int fromTargetY, double &fromPrice) {
        if (fromSlot < 0 || !this.priceScale.calculateRowPrice(fromTargetY, fromPrice, this.timing)) {
            return false;
        }

        if (this.timing != NULL) {
            this.timing.labelCache.scaleHits++;
        }

        this.rows.store(fromSlot, fromTargetY, fromPrice, false);

        return true;
    }

    /**
     * MT5で直接逆変換する。サブウィンドウの価格は呼出元に返すが再利用しない。
     *
     * @param fromCacheable メイン窓の価格を取得した場合だけtrue
     * @return MT5の逆変換の成否
     */
    bool convertOffsetPrice(const int fromSlot, const int fromX, const int fromTargetY,
            double &fromPrice, bool &fromCacheable) {
        fromCacheable = false;
        if (this.timing != NULL && fromSlot < 0) {
            this.timing.labelCache.outside++;
            if (fromX < 0 || fromX >= this.chartWidth) {
                this.timing.labelCache.outsideX++;
            }
            if (fromTargetY < 0 || fromTargetY >= this.chartHeight) {
                this.timing.labelCache.outsideY++;
            }
        }

        // 画面外のXは、同じ表示範囲の価格幅を使う呼出元に任せる。
        // 取得失敗とは区別し、表示範囲が変わるまで時間足の描画結果を保持する。
        if ((fromX < 0 || fromX >= this.chartWidth) && this.chartWidth > 0
                && this.chartHeight > 1 && this.points.getProjectionKey() != "") {
            DrawSyncTiming::recordOffscreenSkip();

            return false;
        }

        if (this.failedAttempts >= 2 && this.failedX == fromX && this.failedY == fromTargetY) {
            this.conversionFailed = true;

            return false;
        }

        int window = 0;
        datetime time = 0;
        ulong started = WaveDrawTiming::startConversion(this.timing);
        bool converted = DrawSyncTiming::inverse(0, fromX, fromTargetY, window, time, fromPrice);
        WaveDrawTiming::finishConversion(this.timing, started, true);
        if (converted) {
            this.failedAttempts = 0;
        } else {
            if (this.failedAttempts == 0 || this.failedX != fromX || this.failedY != fromTargetY) {
                this.failedAttempts = 0;
                this.failedX = fromX;
                this.failedY = fromTargetY;
            }
            this.failedAttempts++;
        }

        if (!converted || window != 0) {
            if (this.timing != NULL) {
                this.timing.labelCache.inverseFail++;
            }

            this.conversionFailed = true;
            if (fromSlot >= 0) {
                this.priceScale.disable();
            }

            return converted;
        }

        if (fromSlot >= 0) {
            this.priceScale.verifyRowPrice(fromTargetY, fromPrice, this.timing);
            this.rows.store(fromSlot, fromTargetY, fromPrice, true);
        }

        fromCacheable = true;

        return true;
    }

    /**
     * 上下FITを適用する前の価格を基準点ごとに保存する。
     */
    void storeOffsetPrice(const int fromIndex, const int fromDistance, const double fromPrice) {
        this.offsets[fromIndex].ready = true;
        this.offsets[fromIndex].distance = fromDistance;
        this.offsets[fromIndex].price = fromPrice;
    }

    /**
     * キャッシュ検索を含めず、基準点の座標変換だけを計測する。
     */
    bool projectPoint(const datetime fromTime, const double fromPrice, int &fromX, int &fromY) {
        ulong started = WaveDrawTiming::startConversion(this.timing);
        bool converted = DrawSyncTiming::project(0, 0, fromTime, fromPrice, fromX, fromY);
        WaveDrawTiming::finishConversion(this.timing, started, false);
        if (!converted) {
            if (this.timing != NULL) {
                this.timing.labelCache.projectFail++;
            }

            this.conversionFailed = true;
        }

        return converted;
    }
};

#endif // MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH
