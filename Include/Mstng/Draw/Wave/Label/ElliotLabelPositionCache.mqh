//+------------------------------------------------------------------+
//|                                     ElliotLabelPositionCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH
#define MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelConversionState.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelCoordinateCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelPositionIndex.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelPriceScale.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelRightPositionCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelRowPriceCache.mqh>
#include <Mstng\Draw\Wave\Label\ElliotLabelViewDiagnostics.mqh>
#include <Mstng\Draw\Wave\WaveDrawTiming.mqh>

/**
 * 同じチャートの波動点は時刻・価格で座標を共有し、上下移動後の価格は時間足別に保持する。
 * 表示範囲と基準点の照合はElliotLabelCoordinateCacheに委ね、追加領域は512点までに制限する。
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
        this.pointsReady = false;
        this.retryView = "";
        this.failedView = "";
        this.localCount = 0;
        this.localRight.clear();
        this.conversion.reset(true);
        this.rightCache.clear();
        this.rightKey = "";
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
        this.timing = fromTiming;
        this.localCount = 0;
        this.localRight.clear();
        this.failedView = "";
        if (this.timing != NULL) {
            this.timing.labelCache.active = true;
        }

        datetime latest = 0;
        int count = 0;
        if (!this.readView(latest, count)) {
            DrawWorkload::recordCheck(labelViewUnavailable);
            if (this.timing != NULL) {
                this.timing.labelCache.invalid = 1;
            }

            // 同じ系列で寸法だけが未取得なら、次の描画で照合するまで成功点に触れない。
            if (this.pointsReady && latest == this.latestBar && count == this.barCount) {
                this.pointsReady = false;
                this.chartWidth = 0;
                this.chartHeight = 0;
                this.conversion.reset(true);
            } else {
                this.clear();
            }

            return;
        }

        this.prepareProjection(latest, count);
        this.preparePriceRows();

        this.latestBar = latest;
        this.barCount = count;
        this.pointsReady = this.points.getProjectionKey() != "";
        if (this.pointsReady) {
            this.rightCache.beginDraw(this.chartHeight);
            this.positionIndex.rebuildIndex(this.points);
        } else {
            DrawWorkload::recordCheck(labelKeyUnavailable);
        }

        this.conversion.reset(!this.pointsReady);
    }

    /**
     * 時間足単位の描画要求に使う表示範囲・価格系列を返す。取得失敗時は再利用しない。
     */
    string getFrameView() {
        string key = this.points.getProjectionKey();
        if (!this.pointsReady || key == "" || this.latestBar <= 0 || this.barCount <= 0) {
            return "";
        }

        return key + StringFormat("/%I64d/%d", (long)this.latestBar, this.barCount);
    }

    /**
     * 変換の失敗や別ウィンドウの価格を含む描画結果は次回再計算する。
     */
    bool hasConversionFailure() const { return this.conversion.hasFailure(); }

    /**
     * 同一の不正範囲でのラベル単独再試行だけを10、20、30秒の順に間引く。
     * 待機中も系列と表示条件を確認し、全描画や欠損復旧には適用しない。
     */
    bool waitForRange(const ulong fromNow) {
        if (this.failedView == "") {
            return false;
        }

        if (this.retryView != this.failedView || fromNow < this.retryTick) {
            this.retryView = this.failedView;
            this.retryDelay = 10000;
        } else if (fromNow - this.retryTick < this.retryDelay) {
            datetime latest = 0;
            int count = 0;
            if (this.readView(latest, count) && latest == this.latestBar && count == this.barCount
                    && this.points.stillInvalid(this.chartWidth, this.chartHeight, this.failedView)) {
                return true;
            }

            this.retryView = "";

            return false;
        } else if (this.retryDelay < 30000) {
            this.retryDelay += 10000;
        }

        this.retryTick = fromNow;

        return false;
    }

    /**
     * ラベルを再配置する場合に、画面座標に依存しない線の再利用に必要な価格系列だけを照合する。
     */
    bool matchesDrawnSeries() const {
        return this.latestBar > 0 && this.barCount > 0
            && this.latestBar == DrawChartViewCache::barTime(_Symbol, _Period, 0)
            && this.barCount == DrawChartViewCache::barCount(_Symbol, _Period);
    }

    /**
     * 前回の描画時の系列と投影条件がそのまま使えるか、座標を作り直さずに確認する。
     */
    bool matchesDrawnView() {
        datetime latest = 0;
        int count = 0;

        return this.pointsReady && this.readView(latest, count)
            && this.latestBar == latest && this.barCount == count
            && this.points.matchesView(0, this.chartWidth, this.chartHeight);
    }

    /**
     * 画面自体が未取得なら全足を再試行し、個別の変換失敗は該当の時間足に限定する。
     */
    void beginFrame() {
        this.conversion.beginFrame(!this.pointsReady || this.chartWidth <= 0 || this.chartHeight <= 1);
    }

    /**
     * 時間足単位でラベルを再利用した場合も、座標と上下移動後の価格を次回に残す。
     */
    void retainFrame(const ENUM_TIMEFRAMES fromTimeFrame) {
        if (this.pointsReady) {
            this.positionIndex.retainFrame(fromTimeFrame, this.offsets);
        }
    }

    /**
     * 同じ時刻・価格の基準点を探し、同じ時間足なら逆変換結果も再利用する。
     * 変換失敗時は登録せず、空きがない場合も既存の候補を上書きしない。
     */
    bool project(const datetime fromTime, const double fromPrice, int &fromX, int &fromY, int &fromIndex,
            const ENUM_TIMEFRAMES fromTimeFrame = PERIOD_CURRENT) {
        fromIndex = -1;
        if (!this.pointsReady || fromTime <= 0) {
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

        fromIndex = this.registerPoint(fromTime, fromPrice, fromX, fromY, fromTimeFrame, sharedOffset);

        return true;
    }

    /**
     * 右端補正に失敗した波動だけを再試行し、同じ表示条件で確認済みの位置を残す。
     */
    bool resolveRightPosition(const int fromX, const int fromY, const double fromPrice,
            datetime &toTime, int &toX) {
        bool resolved = false;
        if (this.failedView != "") {
            resolved = this.localRight.resolve(fromX, fromY, fromPrice, true, this.conversion, toTime, toX);
        } else {
            resolved = this.rightCache.resolve(fromX, fromY, fromPrice, this.pointsReady, this.conversion, toTime, toX);
        }

        if (!resolved) {
            this.conversion.markFailure();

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
        bool tracked = this.pointsReady && fromIndex >= 0 && fromIndex < ArraySize(this.offsets);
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
            bool converted = this.convertOffsetPrice(slot, fromX, fromDistance, targetY, fromPrice, cacheable);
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
    /** 連続して取得できなかった価格範囲の条件。 */
    string retryView;

    /** 前回、同じ価格範囲でラベルのみを描画した時刻。 */
    ulong retryTick;

    /** 同一条件での再試行間隔。 */
    ulong retryDelay;

    /** 表示価格の上下限が不正だったときの画面条件。 */
    string failedView;

    /** 今回の描画内でのみ有効な右端の変換結果。 */
    ElliotLabelRightPositionCache localRight;

    /** 今回の描画で変換に成功した点数。 */
    int localCount;

    /** 変換元の時刻。 */
    datetime localTimes[32];

    /** 変換元の価格。 */
    double localPrices[32];

    /** 変換後の横座標。 */
    int localX[32];

    /** 変換後の縦座標。 */
    int localY[32];

    /** 今回の表示条件が有効で、基準点の索引と移動後の価格を読み書きできる場合true。 */
    bool pointsReady;

    /** 同じ価格系列・表示範囲で共有するラベル右端補正の実測結果。 */
    ElliotLabelRightPositionCache rightCache;

    /** 右端補正の取得時の表示条件。表示条件を取得できなかった直後の再照合にも使用する。 */
    string rightKey;

    /** 逆変換の再試行と時間足ごとの失敗状態。 */
    ElliotLabelConversionState conversion;

    /** 描画ごとに渡される計測先。テスターなど計測無効時はNULL。 */
    WaveDrawTiming *timing;

    /** 表示条件と波動点ごとの時刻・価格・座標。 */
    ElliotLabelCoordinateCache points;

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
     * 最新足・履歴本数とメイン窓の寸法を取得し、全条件が揃った場合だけ寸法を更新する。
     */
    bool readView(datetime &fromLatest, int &fromCount) {
        long width = 0;
        long height = 0;
        fromLatest = DrawChartViewCache::barTime(_Symbol, _Period, 0);
        fromCount = DrawChartViewCache::barCount(_Symbol, _Period);
        if (fromLatest <= 0 || fromCount <= 0
                || !DrawChartViewCache::getInteger(0, CHART_WIDTH_IN_PIXELS, 0, width) || width <= 0
                || !DrawChartViewCache::getInteger(0, CHART_HEIGHT_IN_PIXELS, 0, height) || height <= 1) {
            return false;
        }

        this.chartWidth = (int)width;
        this.chartHeight = (int)height;

        return true;
    }

    /**
     * 波動点の投影条件を更新し、価格系列と有効な投影キーがともに一致したときだけ右端補正を引き継ぐ。
     */
    void prepareProjection(const datetime fromLatest, const int fromCount) {
        ElliotLabelViewDiagnostics diagnostics;
        if (this.timing != NULL) {
            diagnostics.capture(this.points, this.latestBar, this.barCount);
        }

        bool sameSeries = this.latestBar == fromLatest && this.barCount == fromCount;
        // 最大バー数に達した時も、直前足と3点の実測位置が一致する場合だけ平行移動する。
        bool shifted = this.pointsReady && this.latestBar > 0 && fromLatest > this.latestBar
            && (fromCount == this.barCount + 1 || fromCount == this.barCount)
            && DrawChartViewCache::barTime(_Symbol, _Period, 1) == this.latestBar
            && this.points.shiftBar(this.chartWidth, this.chartHeight, this.latestBar, this.timing);
        if (!sameSeries && !shifted && this.latestBar > 0 && this.timing != NULL
                && this.timing.labelCache.shiftRejected == 0) {
            this.timing.labelCache.shiftRejected = 5;
        }

        this.points.prepare(0, this.chartWidth, this.chartHeight, ArraySize(this.offsets), sameSeries || shifted);
        this.failedView = this.points.invalidPriceRange();
        if (this.failedView != this.retryView || this.latestBar != fromLatest || this.barCount != fromCount) {
            this.retryView = "";
        }

        string key = this.points.getProjectionKey();
        bool suspended = key == "" && sameSeries && this.pointsReady;
        if (!suspended) {
            if (key == "") {
                // 寸法と表示キーの取得失敗が連続した場合も、復元候補は1回で破棄する。
                this.points.clear();
            }

            if (!sameSeries || key != this.rightKey) {
                this.rightCache.clear();
            }

            this.rightKey = key;
        }

        if (this.timing != NULL) {
            diagnostics.recordViewChange(this.points, fromLatest, fromCount, this.timing);
        }
    }

    /**
     * 行価格は横方向の変化と切り離し、価格軸の照合結果・上下限・高さで再利用を判定する。
     */
    void preparePriceRows() {
        bool sameScale = this.priceScale.preparePriceScale(this.points, this.chartHeight);
        this.rows.begin(sameScale);
    }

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
     * 空きのある場合だけ座標と時間足固有の移動量を登録し、満杯なら-1を返す。
     */
    int registerPoint(const datetime fromTime, const double fromPrice, const int fromX, const int fromY,
            const ENUM_TIMEFRAMES fromTimeFrame, const int sharedOffset) {
        int fromIndex = this.positionIndex.allocate(fromTime);
        if (fromIndex < 0) {
            if (this.timing != NULL) {
                this.timing.labelCache.full++;
            }

            return fromIndex;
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

        return fromIndex;
    }

    /**
     * 幅が確定した左右の画面外では逆変換を省く。上下だけが範囲外なら価格軸の確定も必要。
     */
    bool skipOutsideView(const int fromSlot, const int fromX, const int fromDistance, const int fromTargetY) {
        bool outsideX = fromX < 0 || fromX >= this.chartWidth;
        bool outsideY = fromTargetY < 0 || fromTargetY >= this.chartHeight;
        if (this.timing != NULL && fromSlot < 0) {
            this.timing.labelCache.outside++;
            if (outsideX) {
                this.timing.labelCache.outsideX++;
            }
            if (outsideY) {
                this.timing.labelCache.outsideY++;
            }
        }

        return this.chartWidth > 0 && this.chartHeight > 1
            && (outsideX || (fromDistance != 0 && outsideY && this.points.getProjectionKey() != ""));
    }

    /**
     * 逆変換失敗または別ウィンドウへの変換時は同じ描画中の価格推定を制限する。
     */
    void recordInvalidInverse(const int fromSlot) {
        if (this.timing != NULL) {
            this.timing.labelCache.inverseFail++;
        }

        this.conversion.markFailure();
        if (fromSlot >= 0) {
            this.priceScale.disable();
        }
    }

    /**
     * MT5で直接逆変換する。サブウィンドウの価格は呼出元に返すが再利用しない。
     *
     * @param fromCacheable メイン窓の価格を取得した場合だけtrue
     * @return MT5の逆変換の成否
     */
    bool convertOffsetPrice(const int fromSlot, const int fromX, const int fromDistance, const int fromTargetY,
            double &fromPrice, bool &fromCacheable) {
        fromCacheable = false;
        if (this.skipOutsideView(fromSlot, fromX, fromDistance, fromTargetY)) {
            DrawSyncTiming::recordOffscreenSkip();

            return false;
        }

        if (this.conversion.shouldSkip(fromX, fromTargetY)) {
            return false;
        }

        int window = 0;
        datetime time = 0;
        ulong started = WaveDrawTiming::startConversion(this.timing);
        bool converted = DrawSyncTiming::inverse(0, fromX, fromTargetY, window, time, fromPrice);
        WaveDrawTiming::finishConversion(this.timing, started, true);
        this.conversion.recordInverse(converted, fromX, fromTargetY);

        if (!converted || window != 0) {
            this.recordInvalidInverse(fromSlot);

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
        // XとYは同じ描画で取得した時刻・価格から独立に参照する。画面未確定時は同一点のみ許可する。
        bool local = fromTime > 0;
        if (local) {
            int timeIndex = -1;
            int priceIndex = -1;
            for (int i = 0; i < this.localCount; i++) {
                if (this.localTimes[i] == fromTime) {
                    timeIndex = i;
                }

                if (this.localPrices[i] == fromPrice) {
                    priceIndex = i;
                }

                if (timeIndex >= 0 && priceIndex >= 0 && (timeIndex == priceIndex || this.pointsReady)) {
                    fromX = this.localX[timeIndex];
                    fromY = this.localY[priceIndex];
                    if (this.timing != NULL && timeIndex != priceIndex) {
                        this.timing.labelCache.axisHits++;
                    }

                    if (this.timing != NULL) {
                        this.timing.labelCache.pointHits++;
                    }

                    return true;
                }
            }

            if (priceIndex >= 0 && this.pointsReady) {
                int retained = this.points.retainedX(fromTime);
                if (retained >= 0 && retained < this.chartWidth) {
                    fromX = retained;
                    fromY = this.localY[priceIndex];
                    if (this.timing != NULL) {
                        this.timing.labelCache.axisHits++;
                        this.timing.labelCache.pointHits++;
                    }

                    return true;
                }
            }
        }

        ulong started = WaveDrawTiming::startConversion(this.timing);
        bool converted = DrawSyncTiming::project(0, 0, fromTime, fromPrice, fromX, fromY);
        WaveDrawTiming::finishConversion(this.timing, started, false);
        if (!converted) {
            if (this.timing != NULL) {
                this.timing.labelCache.projectFail++;
            }

            this.conversion.markFailure();
        } else if (local && this.localCount < ArraySize(this.localTimes)) {
            int index = this.localCount++;
            this.localTimes[index] = fromTime;
            this.localPrices[index] = fromPrice;
            this.localX[index] = fromX;
            this.localY[index] = fromY;
        }

        return converted;
    }
};

#endif // MSTNG_DRAW_ELLIOT_LABEL_POSITION_CACHE_MQH
