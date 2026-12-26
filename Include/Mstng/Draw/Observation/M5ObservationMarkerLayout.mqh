//+------------------------------------------------------------------+
//|                                    M5ObservationMarkerLayout.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_M5OBSERVATION_MARKER_LAYOUT_MQH
#define MSTNG_M5OBSERVATION_MARKER_LAYOUT_MQH

#include <Mstng\Common\DrawSyncTiming.mqh>
#include <Mstng\Common\DrawWorkload.mqh>
#include <Mstng\Database\Query\ZigZagElliotM5ObservationHistoryData.mqh>
#include <Mstng\Draw\Cache\DrawChartViewCache.mqh>
#include <Mstng\Draw\Observation\H1ObservationRepresentativeCache.mqh>
#include <Mstng\Draw\Observation\M5ObservationDrawTiming.mqh>
#include <Mstng\Draw\Observation\M5ObservationMarkerTarget.mqh>
#include <Mstng\Draw\Observation\MarkerHitIndex.mqh>
#include <Mstng\Draw\Observation\MarkerPositionCache.mqh>
#include <Mstng\Draw\Observation\MarkerPriceCache.mqh>
#include <Mstng\Draw\Observation\MarkerProjectionSchedule.mqh>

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
        this.projection.reset();
        this.markerLayoutComplete = false;
    }

    /**
     * 再配置用の作業領域と価格・座標のキャッシュを解放する。
     */
    void clearLayout() {
        this.markerPositions.clear();
        this.markerPositionCache.clear();
        this.markerPriceCache.clear();
        this.projection.cancel(markerCancelOther);
        this.markerLayoutComplete = false;
    }

    /**
     * 描画準備に失敗した場合は表示を維持しない。画面寸法が無効なら座標も破棄する。
     */
    void invalidateLayout(const bool fromResetView) {
        this.markerLayoutComplete = false;
        if (fromResetView) {
            this.projection.cancel(markerCancelView);
            this.markerPositionCache.clear();
        } else {
            this.projection.cancel(markerCancelOther);
        }
    }

    /**
     * 次のタイマーに持ち越した配置処理があるか返す。
     */
    bool hasPendingProjection() { return this.projection.hasPending(); }

    /**
     * 座標を途中まで変換した場合に限り、通常更新の合間にも再開する。
     */
    bool hasMarkerSlice() { return this.projection.cursor() > 0; }

    /**
     * 観測配列の入れ替えや再開条件の不一致で、旧添字の途中結果だけを破棄する。
     */
    void cancelPartialLayout(const ENUM_DRAW_CHECK_DETAIL fromReason = markerCancelRecords) {
        if (this.projection.cursor() > 0) {
            this.markerPositionCache.clear();
            this.markerPositions.reset();
            this.markerLayoutComplete = false;
            this.projection.cancel(fromReason);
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
        if (!this.markerLayoutComplete || this.hasPendingProjection()) {
            return false;
        }

        bool sameLows = this.markerPriceCache.canKeepLows(this.markerSymbol(), this.markerPeriod(),
            DrawChartViewCache::getProjectionRevision(this.chartId));
        if (!sameLows && !this.markerPriceCache.canRefreshLows()) {
            return false;
        }

        int width = (int)DrawChartViewCache::getInteger(this.chartId, CHART_WIDTH_IN_PIXELS, 0);
        int height = (int)DrawChartViewCache::getInteger(this.chartId, CHART_HEIGHT_IN_PIXELS, 0);
        if (width <= 0 || height <= 0 || !this.markerPositionCache.matchesView(this.chartId, width, height)) {
            return false;
        }

        if (sameLows) {
            return true;
        }

        // H1代表は観測配列内で飛び飛びになるため、実際に配置した点から3件を選ぶ。
        int count = this.markerPositions.getCount();

        return count >= 3 && this.markerPositionCache.matchesUnshiftedPoints(this.chartId,
            this.markerPositions.getRecordIndex(0), this.markerPositions.getRecordIndex(count / 2),
            this.markerPositions.getRecordIndex(count - 1)) && this.markerPriceCache.refreshUnchangedLows();
    }

    /**
     * チャートへの書き込み前に、価格と表示対象の座標をまとめて取得する。
     * @return 作業領域の確保失敗時だけfalse。保留はhasPendingProjectionで確認する。
     */
    bool prepareMarkerPositions(const M5ObservationHistoryRecord &fromRecords[],
            const ENUM_TIMEFRAMES fromPeriod, M5ObservationDrawTiming *fromTiming,
            const int fromWidth, const int fromHeight, H1ObservationRepresentativeCache &fromHours) {
        int recordCount = ArraySize(fromRecords);
        ulong phaseStarted = GetMicrosecondCount();
        string symbol = this.markerSymbol();
        int targetCount = M5ObservationMarkerTarget::countTargets(fromPeriod, recordCount, fromHours);
        if (this.projection.alreadyDeferred()) {
            return true;
        }

        // 再開確認で使った時間は、途中結果を破棄して先頭から変換する場合も今回の予算に含める。
        bool includeCheckTime = this.projection.cursor() > 0;
        ulong sliceStarted = phaseStarted;
        if (includeCheckTime) {
            ENUM_DRAW_CHECK_DETAIL reason = markerCancelView;
            if (this.canResumeProjection(symbol, fromPeriod, fromWidth, fromHeight, targetCount, reason)) {
                M5ObservationDrawTiming::record(fromTiming, markerView, phaseStarted);
                this.collectMarkerPositions(fromRecords, fromPeriod, fromTiming, fromWidth, fromHeight,
                    fromHours, targetCount, sliceStarted);

                return true;
            }

            this.cancelPartialLayout(reason);
        }

        bool ratesReady = this.prepareMarkerRates(fromRecords, symbol, fromPeriod);
        phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerRates, phaseStarted);
        if (ratesReady) {
            ulong tick = GetTickCount64();
            bool canVerify = this.markerLayoutComplete && this.markerPriceCache.isSeriesReused()
                && this.projection.canVerifyView(fromWidth, fromHeight, targetCount, DrawChartViewCache::getViewRevision(), tick);
            bool verified = this.preparePositionCache(fromRecords, fromPeriod, fromHours, targetCount,
                fromWidth, fromHeight, canVerify);
            bool missing = this.markerPositionCache.missingMarkerView();
            bool held = this.projection.holdView(!missing, tick, verified, this.markerLayoutComplete);
            if (held || verified) {
                // 検証済みの配置だけをそのまま描画に渡す。保留中は呼出側で描画と操作判定を見送る。
                this.markerLayoutComplete = verified;
                if (verified && fromTiming != NULL) {
                    this.countVerifiedPositions(fromTiming, targetCount);
                }

                M5ObservationDrawTiming::record(fromTiming, markerView, phaseStarted);

                return true;
            }

            this.markerLayoutComplete = this.markerPositionCache.getProjectionKey() != "";
            if (missing && canVerify) {
                // 検証失敗後の再配置では基準点の実測時間も分割予算に含める。
                includeCheckTime = true;
            }
        } else {
            this.markerLayoutComplete = false;
            this.projection.reset();
            this.markerPositionCache.clear();
        }
        M5ObservationDrawTiming::record(fromTiming, markerView, phaseStarted);

        if (!this.markerPositions.reserve(recordCount)) {
            return false;
        }

        if (ratesReady) {
            if (!includeCheckTime) {
                sliceStarted = GetMicrosecondCount();
            }

            this.collectMarkerPositions(fromRecords, fromPeriod, fromTiming, fromWidth, fromHeight,
                fromHours, targetCount, sliceStarted);
        }

        return true;
    }

private:
    /** 配置対象チャート。 */
    long chartId;

    /** 同じ価格系列・表示条件で成功したマーカー座標。 */
    MarkerPositionCache markerPositionCache;

    /** マーカー配置に使用する価格と再利用状態。 */
    MarkerPriceCache markerPriceCache;

    /** 全件の価格と座標が揃い、再照合できる配置が残っている場合true。 */
    bool markerLayoutComplete;

    /** 座標変換の保留と再開を管理する。 */
    MarkerProjectionSchedule projection;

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
     * 同じ観測添字で座標を参照できるか、対象足の時刻を照合する。
     */
    bool matchesMarkerRecords(const M5ObservationHistoryRecord &fromRecords[], const ENUM_TIMEFRAMES fromPeriod,
            H1ObservationRepresentativeCache &fromHours, const int fromCount, const bool fromOrdered = false,
            const bool fromCheckLows = false) {
        datetime previousTime = 0;
        for (int i = 0; i < fromCount; i++) {
            int index = M5ObservationMarkerTarget::targetIndex(fromPeriod, i, fromHours);
            datetime time = M5ObservationMarkerTarget::targetTime(fromPeriod, fromRecords[index].barTime);
            if (time <= 0 || this.markerPositionCache.getBarTime(index) != time) {
                return false;
            }

            if (fromOrdered && (index != i || time <= previousTime)) {
                return false;
            }

            if (fromCheckLows) {
                double low = 0.0;
                if (!this.markerPriceCache.getLow(time, low) || !this.markerPositionCache.matchesPendingLow(index, low)) {
                    return false;
                }
            }

            previousTime = time;
        }

        return true;
    }

    /**
     * 価格の再取得や新規足の検証を、同じ観測添字による直接参照より優先する。
     */
    ENUM_MARKER_POSITION_MODE positionMode(const M5ObservationHistoryRecord &fromRecords[],
            const ENUM_TIMEFRAMES fromPeriod, H1ObservationRepresentativeCache &fromHours, const int fromCount) {
        if (!this.markerPriceCache.canReusePositions()) {
            return markerPositionRebuild;
        }

        if (this.markerPriceCache.hasAdvanced()) {
            return markerPositionAdvanced;
        }

        if (this.markerPriceCache.hasRefreshed()) {
            // 欠測や代表足の間引きがなく、退避後と同じ順序で3点を照合できる場合に限る。
            if (fromCount >= 3 && fromCount == ArraySize(fromRecords)
                    && this.matchesMarkerRecords(fromRecords, fromPeriod, fromHours, fromCount, true)) {
                return markerPositionAlignedRefresh;
            }

            return markerPositionRefreshed;
        }

        if (this.matchesMarkerRecords(fromRecords, fromPeriod, fromHours, fromCount)) {
            return markerPositionDirect;
        }

        return markerPositionOverlap;
    }

    /**
     * H1代表一覧の件数にかかわらず元の記録添字で座標を保持する。
     * @return 表示条件が不明でも直前の完了済み配置を検証できた場合true。
     */
    bool preparePositionCache(const M5ObservationHistoryRecord &fromRecords[], const ENUM_TIMEFRAMES fromPeriod,
            H1ObservationRepresentativeCache &fromHours, const int fromCount, const int fromWidth, const int fromHeight,
            const bool fromVerify) {
        ENUM_MARKER_POSITION_MODE mode = this.positionMode(fromRecords, fromPeriod, fromHours, fromCount);
        // H1は観測添字が飛ぶため、復元時は実際の代表記録から3点を選ぶ。
        if (mode == markerPositionDirect && fromCount >= 3 && (fromVerify || this.markerPositionCache.missingMarkerView())) {
            int first = M5ObservationMarkerTarget::targetIndex(fromPeriod, 0, fromHours);
            int middle = M5ObservationMarkerTarget::targetIndex(fromPeriod, fromCount / 2, fromHours);
            int last = M5ObservationMarkerTarget::targetIndex(fromPeriod, fromCount - 1, fromHours);
            this.markerPositionCache.prepareMarkers(this.chartId, fromWidth, fromHeight, ArraySize(fromRecords), mode,
                first, middle, last, fromVerify);

            return fromVerify && this.markerPositionCache.missingMarkerView()
                && this.matchesMarkerRecords(fromRecords, fromPeriod, fromHours, fromCount, false, true)
                && this.markerPositionCache.matchesUnshiftedPoints(this.chartId, first, middle, last);
        }

        this.markerPositionCache.prepareMarkers(this.chartId, fromWidth, fromHeight, ArraySize(fromRecords), mode);

        return false;
    }

    /**
     * 配置を再利用した全件と、描画側で数えない画面外の件数を記録する。
     */
    void countVerifiedPositions(M5ObservationDrawTiming *fromTiming, const int fromCount) {
        int visible = this.markerPositions.getCount();
        for (int i = 0; i < fromCount; i++) {
            fromTiming.countPosition(markerHitDirect);
            if (i >= visible) {
                fromTiming.countMarker(false);
            }
        }
    }

    /**
     * 前回の表示範囲、系列、未確定足の安値と座標が有効な間だけ途中結果を引き継ぐ。
     */
    bool canResumeProjection(const string fromSymbol, const ENUM_TIMEFRAMES fromPeriod,
            const int fromWidth, const int fromHeight, const int fromCount, ENUM_DRAW_CHECK_DETAIL &fromReason) {
        if (!this.projection.matchesRange(fromWidth, fromHeight, fromCount, DrawChartViewCache::getViewRevision(), fromReason)
                || !this.markerPositionCache.matchesPartialView(this.chartId, fromWidth, fromHeight)
                || (this.markerPositionCache.missingMarkerView() && !this.projection.matchesAnchors(this.chartId))) {
            return false;
        }

        fromReason = markerCancelPrice;

        return this.markerPriceCache.canResumeLows(fromSymbol, fromPeriod, DrawChartViewCache::getProjectionRevision(this.chartId));
    }

    /**
     * M5の全対象またはH1の代表だけを配置し、表示対象外の件数も記録する。
     * 再開確認で予算を使い切っても、次の1件を処理してから保留する。
     */
    void collectMarkerPositions(const M5ObservationHistoryRecord &fromRecords[], const ENUM_TIMEFRAMES fromPeriod,
            M5ObservationDrawTiming *fromTiming, const int fromWidth, const int fromHeight,
            H1ObservationRepresentativeCache &fromHours, const int fromCount, const ulong fromStarted) {
        long revision = DrawChartViewCache::getViewRevision();
        // 座標キャッシュの確保に失敗した場合は再開時に照合できないため、一度で直接変換する。
        bool canPause = this.markerPositionCache.getProjectionKey() != "" || this.markerPositionCache.missingMarkerView();
        for (int i = this.projection.cursor(); i < fromCount; i++) {
            int markerIndex = M5ObservationMarkerTarget::targetIndex(fromPeriod, i, fromHours);
            bool positioned = this.prepareMarkerPosition(fromRecords[markerIndex], markerIndex,
                fromWidth, fromHeight, fromPeriod, fromTiming);
            if (!positioned && fromTiming != NULL) {
                fromTiming.countMarker(false);
            }

            if (canPause && this.projection.pauseIfDue(fromStarted, i + 1, fromCount, fromWidth, fromHeight, revision)) {
                return;
            }
        }

        this.projection.finishSlice(fromCount, fromWidth, fromHeight, revision);
    }

    /**
     * 観測からマーカーの時刻範囲を求め、価格キャッシュを準備する。
     * H1は観測時刻を時間単位へ揃え、H1系列だけを取得する。
     */
    bool prepareMarkerRates(const M5ObservationHistoryRecord &fromRecords[], const string fromSymbol,
            const ENUM_TIMEFRAMES fromPeriod) {
        datetime startTime = 0;
        datetime endTime = 0;
        long revision = 0;
        if (M5ObservationMarkerTarget::resolveRateRange(fromRecords, fromPeriod, startTime, endTime)) {
            revision = DrawChartViewCache::getProjectionRevision(this.chartId);
        }

        return this.markerPriceCache.prepare(fromSymbol, fromPeriod, startTime, endTime, false, revision);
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
            if (fromTiming != NULL) {
                fromTiming.countPosition(markerNoPrice);
            }

            return false;
        }

        datetime markerTime = M5ObservationMarkerTarget::targetTime(fromPeriod, fromRecord.barTime);
        ulong phaseStarted = GetMicrosecondCount();
        double low = 0.0;
        if (!this.markerPriceCache.getLow(markerTime, low) || low <= 0.0) {
            this.markerLayoutComplete = false;
            if (fromTiming != NULL) {
                fromTiming.countPosition(markerNoPrice);
            }

            M5ObservationDrawTiming::record(fromTiming, markerPosition, phaseStarted);

            return false;
        }

        int positionX = 0;
        int positionY = 0;
        MarkerPositionResult result;
        bool positioned = this.markerPositionCache.getMarker(fromIndex, markerTime, low, positionX, positionY, result);
        if (fromTiming != NULL) {
            fromTiming.countPosition(result);
        }

        if (!positioned) {
            phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerPosition, phaseStarted);
            positioned = DrawSyncTiming::project(this.chartId, 0, markerTime, low, positionX, positionY);
            phaseStarted = M5ObservationDrawTiming::record(fromTiming, markerProjection, phaseStarted);
            if (positioned && this.markerPositionCache.missingMarkerView()) {
                this.projection.capture(markerTime, low, positionX, positionY);
            } else if (positioned) {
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
