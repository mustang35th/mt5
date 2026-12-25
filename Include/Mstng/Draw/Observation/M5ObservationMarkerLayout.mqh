//+------------------------------------------------------------------+
//|                                    M5ObservationMarkerLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5OBSERVATION_MARKER_LAYOUT_MQH
#define MSTNG_M5OBSERVATION_MARKER_LAYOUT_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Observation\H1ObservationRepresentativeCache.mqh>
#include <Mstng\Draw\Observation\M5ObservationDrawTiming.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerTarget.mqh>
#include <Mstng\Draw\Observation\MarkerHitIndex.mqh>
#include <Mstng\Draw\Observation\MarkerPositionCache.mqh>
#include <Mstng\Draw\Observation\MarkerPriceCache.mqh>

/**
 * 保存観測の価格と座標をまとめて取得し、描画候補を元の観測添字で保持する。
 * H1では前後移動と同じ代表一覧を参照する。描画成否やクリック判定は扱わない。
 */
class M5ObservationMarkerLayout {
public:
    /** 今回の表示範囲内の座標。描画に成功した要素だけが別途クリック対象になる。 */
    MarkerHitIndex markerPositions;

    /**
     * 価格の取得と座標変換を行うチャートを指定する。
     */
    M5ObservationMarkerLayout(const long fromChartId) {
        this.chartId = fromChartId;
        this.markerLayoutComplete = false;
    }

    /**
     * 再配置用の作業領域と価格・座標のキャッシュを解放する。
     */
    void clearLayout() {
        this.markerPositions.clear();
        this.markerPositionCache.clear();
        this.markerPriceCache.clear();
        this.markerLayoutComplete = false;
    }

    /**
     * 描画準備に失敗した場合は表示を維持しない。画面寸法が無効なら座標も破棄する。
     */
    void invalidateLayout(const bool fromResetView) {
        this.markerLayoutComplete = false;
        if (fromResetView) {
            this.markerPositionCache.clear();
        }
    }

    /**
     * 自チャートの時間足は描画時に端末へ再照会しない。
     */
    ENUM_TIMEFRAMES markerPeriod() const {
        if (this.chartId == 0) {
            return _Period;
        }

        return ChartPeriod(this.chartId);
    }

    /**
     * 前回の配置が完了し、安値と表示条件が引き続き有効か確認する。
     */
    bool canKeepLayout() {
        if (!this.markerLayoutComplete) {
            return false;
        }

        if (!this.markerPriceCache.canKeepLows(this.markerSymbol(), this.markerPeriod())) {
            return false;
        }

        int width = (int)DrawChartViewCache::getInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);
        int height = (int)DrawChartViewCache::getInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);

        return width > 0 && height > 0 && this.markerPositionCache.matchesView(this.chartId, width, height);
    }

    /**
     * チャートへの書き込み前に、価格と表示対象の座標をまとめて取得する。
     */
    void prepareMarkerPositions(const M5ObservationHistoryRecord &fromRecords[],
            const ENUM_TIMEFRAMES fromPeriod, M5ObservationDrawTiming *fromTiming,
            const int fromWidth, const int fromHeight, H1ObservationRepresentativeCache &fromHours) {
        int recordCount = ArraySize(fromRecords);
        ulong phaseStarted = GetMicrosecondCount();
        string symbol = this.markerSymbol();
        bool ratesReady = this.prepareMarkerRates(fromRecords, symbol, fromPeriod);
        this.markerLayoutComplete = ratesReady;
        phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerRates, phaseStarted);
        int targetCount = 0;
        if (ratesReady) {
            targetCount = M5ObservationMarkerTarget::countTargets(fromPeriod, recordCount, fromHours);
            bool sameRecords = this.markerPriceCache.canReusePositions() && !this.markerPriceCache.hasAdvanced()
                && !this.markerPriceCache.hasRefreshed();
            if (sameRecords) {
                for (int i = 0; i < targetCount; i++) {
                    int index = M5ObservationMarkerTarget::targetIndex(fromPeriod, i, fromHours);
                    datetime time = M5ObservationMarkerTarget::targetTime(fromPeriod, fromRecords[index].barTime);
                    if (time <= 0 || this.markerPositionCache.getBarTime(index) != time) {
                        sameRecords = false;
                        break;
                    }
                }
            }

            this.markerPositionCache.prepareMarkers(this.chartId, fromWidth, fromHeight, recordCount,
                this.markerPriceCache.canReusePositions(), this.markerPriceCache.hasAdvanced(), sameRecords,
                this.markerPriceCache.hasRefreshed());
        } else {
            this.markerPositionCache.clear();
        }
        M5ObservationDrawTiming::record(fromTiming, markerView, phaseStarted);

        if (ratesReady) {
            // H1だけ代表一覧を経由し、座標キャッシュには常に元の記録添字を渡す。
            for (int i = 0; i < targetCount; i++) {
                int markerIndex = M5ObservationMarkerTarget::targetIndex(fromPeriod, i, fromHours);
                bool positioned = this.prepareMarkerPosition(fromRecords[markerIndex], markerIndex,
                    fromWidth, fromHeight, fromPeriod, fromTiming);
                if (!positioned && fromTiming != NULL) {
                    fromTiming.countMarker(false);
                }
            }
        }
    }

private:
    /** 配置対象チャート。 */
    long chartId;

    /** 同じ価格系列・表示条件で成功したマーカー座標。 */
    MarkerPositionCache markerPositionCache;

    /** マーカー配置に使用する価格と再利用状態。 */
    MarkerPriceCache markerPriceCache;

    /** 価格取得・座標変換が全件完了した場合true。 */
    bool markerLayoutComplete;

    /**
     * 自チャートの銘柄は再描画と配置確認の両方で定義済み変数を使用する。
     */
    string markerSymbol() const {
        if (this.chartId == 0) {
            return _Symbol;
        }

        return ChartSymbol(this.chartId);
    }

    /**
     * 観測からマーカーの時刻範囲を求め、価格キャッシュを準備する。
     * H1は観測時刻を時間単位へ揃え、H1系列だけを取得する。
     */
    bool prepareMarkerRates(const M5ObservationHistoryRecord &fromRecords[], const string fromSymbol,
            const ENUM_TIMEFRAMES fromPeriod) {
        datetime startTime = 0;
        datetime endTime = 0;
        for (int i = 0; i < ArraySize(fromRecords); i++) {
            datetime markerTime = fromRecords[i].barTime;
            if (markerTime <= 0) {
                continue;
            }

            markerTime = M5ObservationMarkerTarget::targetTime(fromPeriod, markerTime);
            if (startTime == 0 || markerTime < startTime) {
                startTime = markerTime;
            }
            if (markerTime > endTime) {
                endTime = markerTime;
            }
        }

        return this.markerPriceCache.prepare(fromSymbol, fromPeriod, startTime, endTime);
    }

    /**
     * 共有したチャート足の安値を画面座標へ変換し、その下へ目印を配置する。
     * 保存値の価格や波動にはチャートの現在値を混ぜない。
     */
    bool prepareMarkerPosition(const M5ObservationHistoryRecord &fromRecord, const int fromIndex,
            const int fromWidth, const int fromHeight, const ENUM_TIMEFRAMES fromPeriod,
            M5ObservationDrawTiming *fromTiming = NULL) {
        if (fromRecord.barTime <= 0) {
            this.markerLayoutComplete = false;

            return false;
        }

        datetime markerTime = M5ObservationMarkerTarget::targetTime(fromPeriod, fromRecord.barTime);
        ulong phaseStarted = GetMicrosecondCount();
        double low = 0.0;
        if (!this.markerPriceCache.getLow(markerTime, low) || low <= 0.0) {
            this.markerLayoutComplete = false;
            M5ObservationDrawTiming::record(fromTiming, markerPosition, phaseStarted);

            return false;
        }

        int positionX = 0;
        int positionY = 0;
        bool positioned = this.markerPositionCache.getMarker(fromIndex, markerTime, low, positionX, positionY);
        if (positioned) {
            if (fromTiming != NULL) {
                fromTiming.countReusedPosition();
            }
        } else {
            phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerPosition, phaseStarted);
            positioned = DrawSyncTiming::project(this.chartId, 0, markerTime, low, positionX, positionY);
            phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerProjection, phaseStarted);
            if (positioned) {
                this.markerPositionCache.store(fromIndex, markerTime, low, positionX, positionY);
            }
        }

        M5ObservationDrawTiming::record(fromTiming, markerPosition, phaseStarted);
        if (!positioned || positionX < 5 || positionX >= fromWidth - 6) {
            if (!positioned) {
                this.markerLayoutComplete = false;
            }

            return false;
        }

        positionY = MathMax(18, MathMin(fromHeight - 24, positionY + 12));

        return this.markerPositions.add(fromIndex, positionX, positionY);
    }
};

#endif // MSTNG_M5OBSERVATION_MARKER_LAYOUT_MQH
