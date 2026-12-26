//+------------------------------------------------------------------+
//|                                             MarkerPriceCache.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_MARKER_PRICE_CACHE_MQH
#define MSTNG_DRAW_MARKER_PRICE_CACHE_MQH

#include <Mstng\Draw\Observation\MarkerSeriesState.mqh>

/**
 * 同じ描画区間の次の価格準備に限り、照合済みの未確定足を引き継ぐ。
 */
struct MarkerRateCheck {
    /** 最新足を照合した描画区間。0は引継ぎなし。 */
    long revision;

    /** 最新足の確認時刻。時刻逆行時は確認結果を破棄する。 */
    ulong tick;

    /** 確認済みの最新足に対応する保持配列の添字。 */
    int index;

    /** 既存の描画価格とは別に保持する最新足の確認結果。 */
    MqlRates rate;

    /**
     * 照合結果を保持する。描画区間外では引き継がない。
     */
    void capture(const long fromRevision, const ulong fromTick, const int fromIndex, const MqlRates &fromRate) {
        if (fromRevision <= 0) {
            return;
        }

        this.revision = fromRevision;
        this.tick = fromTick;
        this.index = fromIndex;
        this.rate = fromRate;
    }

    /**
     * 描画区間の一致を判定し、結果にかかわらず今回で引継ぎを終了する。
     */
    bool consumeRevision(const long fromRevision) {
        bool matches = fromRevision > 0 && fromRevision == this.revision;
        this.revision = 0;

        return matches;
    }
};

/**
 * マーカー配置用のチャート価格を保持し、範囲・系列の変更時に取り直す。
 * 未確定足の確認結果は同じ描画区間の直後の配置に限り再利用する。
 */
class MarkerPriceCache {
public:
    /**
     * 価格を保持しない状態で初期化する。
     */
    MarkerPriceCache() {
        this.clear();
        ArraySetAsSeries(this.markerRates, false);
    }

    /**
     * 保持価格と再利用条件を解除する。
     */
    void clear() {
        this.resetLookup();
        this.markerRateLatestUsed = false;
        ZeroMemory(this.checkedRate);
        ArrayFree(this.markerRates);
        this.markerRateCount = 0;
        ZeroMemory(this.series);
    }

    /**
     * 同じ範囲・系列は再利用し、含まれる未確定足だけを取り直す。
     * 系列変更・60秒経過時は全体を更新する。取得失敗時は前回値を使用しない。
     * @param fromCheckOnly trueの場合は保持中の系列と未確定足の安値を照合する。
     * @param fromStartTime 必要なチャート足の開始時刻。
     * @param fromEndTime 必要なチャート足の終了時刻。範囲に含める。
     * @param fromRevision 描画区間の識別値。0の場合は確認結果を引き継がない。
     * @param fromResume 分割再開時に限り、まだ参照していない末尾の最新足の安値更新を許可する。
     * @return 指定範囲の価格を1本以上取得できた場合true。
     */
    bool prepare(const string fromSymbol, const ENUM_TIMEFRAMES fromPeriod,
            const datetime fromStartTime, const datetime fromEndTime, const bool fromCheckOnly = false,
            const long fromRevision = 0, const bool fromResume = false) {
        this.resetLookup();
        if (!fromCheckOnly) {
            this.markerRateLatestUsed = false;
        }

        bool sameRevision = this.checkedRate.consumeRevision(fromRevision);

        if (fromStartTime <= 0 || fromEndTime < fromStartTime) {
            this.markerRateCount = 0;

            return false;
        }

        MarkerSeriesState current;
        this.loadSeriesState(current, fromSymbol, fromPeriod, fromStartTime, fromEndTime);
        ENUM_MARKER_SERIES_CHANGE change = current.compare(this.series, this.markerRateCount);
        if (fromCheckOnly && change == markerSeriesExpired && (fromPeriod == PERIOD_M5 || fromPeriod == PERIOD_H1)) {
            this.markerRateExpiryTick = current.tick;

            return false;
        }

        if (change == markerSeriesSame) {
            if (current.lastBar < fromStartTime || current.lastBar > fromEndTime) {
                this.markerRatesReused = true;

                return true;
            }

            // 新規足・履歴変更・期限切れを除外してから、確認済みの未確定足を一度だけ配置に使う。
            if (!fromCheckOnly && sameRevision && current.tick >= this.checkedRate.tick
                    && this.checkedRate.rate.time == current.lastBar) {
                this.markerRates[this.checkedRate.index] = this.checkedRate.rate;
                this.markerRatesReused = true;

                return true;
            }

            int index = this.findMarkerRateIndex(current.lastBar);
            if (index >= 0) {
                return this.reuseCurrentRates(current, index, fromCheckOnly, fromRevision, fromResume);
            }

            // 最新足の不足時は確認だけで成功とせず、通常更新で範囲全体を取り直す。
        }

        return !fromCheckOnly && this.reloadRates(current, change);
    }

    /**
     * 期限切れ後に時刻列が一致し、座標の再検証が必要かを返す。
     */
    bool hasRefreshed() { return this.markerRateRefreshed; }

    /**
     * 連続した1本の追加で座標の再検証が必要かを返す。
     */
    bool hasAdvanced() { return this.markerRateAdvanced; }

    /**
     * 前回の価格系列を再利用した場合だけtrue。最新足だけの更新を含む。
     */
    bool isSeriesReused() { return this.markerRatesReused; }

    /**
     * 同じ系列内の再利用・範囲変更時だけ時刻と安値による座標照合を許可する。
     */
    bool canReusePositions() {
        return this.isSeriesReused() || this.markerRateOverlap || this.markerRateAdvanced || this.markerRateRefreshed;
    }

    /**
     * 前回描画した範囲でマーカーの基準価格を維持できる場合だけtrue。
     */
    bool canKeepLows(const string fromSymbol, const ENUM_TIMEFRAMES fromPeriod, const long fromRevision = 0) {
        return this.markerRateCount > 0
            && this.prepare(fromSymbol, fromPeriod, this.series.startTime, this.series.endTime, true, fromRevision);
    }

    /**
     * 分割済みの座標に影響しない未処理の最新足だけ、再開前に安値を更新できる。
     * 期限を迎えた場合は全足の時刻と、それ以外の安値が一致することを確認する。
     */
    bool canResumeLows(const string fromSymbol, const ENUM_TIMEFRAMES fromPeriod, const long fromRevision) {
        return this.markerRateCount > 0
            && (this.prepare(fromSymbol, fromPeriod, this.series.startTime, this.series.endTime, true, fromRevision, true)
                || (this.canRefreshLows() && this.refreshUnchangedLows(true)));
    }

    /**
     * 直前の確認で同一価格系列の再取得期限だけが到来した場合true。
     */
    bool canRefreshLows() {
        return this.markerRateExpiryTick > 0;
    }

    /**
     * 全件を再取得し、時刻と安値が一致した場合だけ期限を更新する。分割再開時は未処理の最新安値を除く。
     * 不一致・取得失敗では前回描画した価格を維持し、通常描画の再取得へ戻す。
     */
    bool refreshUnchangedLows(const bool fromResume = false) {
        if (!this.canRefreshLows()) {
            return false;
        }

        ulong checkedTick = this.markerRateExpiryTick;
        this.markerRateExpiryTick = 0;
        MqlRates rates[];
        int copied = CopyRates(this.series.symbol, this.series.period, this.series.startTime, this.series.endTime, rates);
        if (copied != this.markerRateCount || copied > ArraySize(rates)) {
            return false;
        }

        for (int i = 0; i < copied; i++) {
            if (rates[i].time != this.markerRates[i].time) {
                return false;
            }

            if (rates[i].low != this.markerRates[i].low && (!fromResume || !this.updateUnusedLow(i, rates[i]))) {
                return false;
            }
        }

        this.series.tick = checkedTick;

        return true;
    }

    /**
     * 完全一致する時刻の安値を返す。履歴の隙間を近隣足で補わない。
     * @param fromLow 取得した安値。見つからない場合は0。
     * @return 対応する足を保持している場合true。
     */
    bool getLow(const datetime fromTime, double &fromLow) {
        if (fromTime == this.series.lastBar) {
            this.markerRateLatestUsed = true;
        }

        fromLow = 0.0;
        int rateIndex = this.markerRateNextIndex;
        if (rateIndex >= this.markerRateCount || this.markerRates[rateIndex].time != fromTime) {
            rateIndex = this.findMarkerRateIndex(fromTime);
            if (rateIndex < 0) {
                return false;
            }
        }

        this.markerRateNextIndex = rateIndex + 1;
        fromLow = this.markerRates[rateIndex].low;

        return true;
    }

private:
    /** 描画内で共有するチャート足の時刻・安値。古い足から格納する。 */
    MqlRates markerRates[];

    /** 今回の準備で価格系列を再利用した場合true。 */
    bool markerRatesReused;

    /** 同じ履歴で価格取得範囲を変更し、前回と重なる期間がある場合true。 */
    bool markerRateOverlap;

    /** 直前の系列に連続する新規足を検出したか。 */
    bool markerRateAdvanced;

    /** 定期再取得前後で全バーの時刻が一致した状態 */
    bool markerRateRefreshed;

    /** 同じ価格系列の期限切れを確認した時刻。再取得候補がない場合は0。 */
    ulong markerRateExpiryTick;

    /** 今回取得できたチャート足の本数。取得失敗時は0。 */
    int markerRateCount;

    /** 時刻順に安値を取得するときの次の候補。 */
    int markerRateNextIndex;

    /** 今回の配置で最新足を参照済みならtrue。画面外や変換失敗も含む。 */
    bool markerRateLatestUsed;

    /** 最後に価格を全件取得したときの系列。 */
    MarkerSeriesState series;

    /** 同じ描画区間の直前に照合した未確定足。 */
    MarkerRateCheck checkedRate;

    /**
     * 保持価格を残し、今回の照合位置と再利用の判定結果だけを初期化する。
     */
    void resetLookup() {
        this.markerRatesReused = false;
        this.markerRateOverlap = false;
        this.markerRateAdvanced = false;
        this.markerRateRefreshed = false;
        this.markerRateExpiryTick = 0;
        this.markerRateNextIndex = 0;
    }

    /**
     * 時刻列と同期状態を取得する。未同期の系列は再利用対象にしない。
     */
    void loadSeriesState(MarkerSeriesState &fromCurrent, const string fromSymbol,
            const ENUM_TIMEFRAMES fromPeriod, const datetime fromStartTime, const datetime fromEndTime) {
        fromCurrent.symbol = fromSymbol;
        fromCurrent.period = fromPeriod;
        fromCurrent.startTime = fromStartTime;
        fromCurrent.endTime = fromEndTime;
        fromCurrent.lastBar = (datetime)SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_LASTBAR_DATE);
        fromCurrent.firstBar = (datetime)SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_FIRSTDATE);
        fromCurrent.count = SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_BARS_COUNT);
        if (SeriesInfoInteger(fromSymbol, fromPeriod, SERIES_SYNCHRONIZED) == 0) {
            fromCurrent.count = 0;
        }

        fromCurrent.tick = GetTickCount64();
    }

    /**
     * 最新足だけ再取得する。通常の確認時は安値を比較し、前回の価格を維持する。
     */
    bool reuseCurrentRates(const MarkerSeriesState &fromCurrent, const int fromIndex, const bool fromCheckOnly,
            const long fromRevision, const bool fromResume) {
        MqlRates latestRate[1];
        if (CopyRates(fromCurrent.symbol, fromCurrent.period, fromCurrent.lastBar, 1, latestRate) != 1
                || latestRate[0].time != fromCurrent.lastBar) {
            this.markerRateCount = 0;

            return false;
        }

        if (fromCheckOnly) {
            if (fromResume && this.updateUnusedLow(fromIndex, latestRate[0])) {
                return true;
            }

            this.checkedRate.capture(fromRevision, fromCurrent.tick, fromIndex, latestRate[0]);

            return this.markerRates[fromIndex].low == latestRate[0].low;
        }

        this.markerRates[fromIndex] = latestRate[0];
        this.markerRatesReused = true;

        return true;
    }

    /**
     * 時刻が変わらず、末尾にある未確定足をまだ配置に使用していない場合だけ安値を反映する。
     */
    bool updateUnusedLow(const int fromIndex, const MqlRates &fromRate) {
        if (this.markerRateLatestUsed || fromIndex != this.markerRateCount - 1 || fromRate.low <= 0.0
                || fromRate.time != this.series.lastBar || fromRate.time != this.series.endTime) {
            return false;
        }

        this.markerRates[fromIndex].low = fromRate.low;

        return true;
    }

    /**
     * 定期再取得時の座標照合用に前回の時刻列を保存する。
     */
    bool capturePreviousTimes(datetime &fromTimes[]) {
        int count = this.markerRateCount;
        if (count < 3 || ArrayResize(fromTimes, count) != count) {
            return false;
        }

        for (int i = 0; i < count; i++) {
            fromTimes[i] = this.markerRates[i].time;
        }

        return true;
    }

    /**
     * 本数と全バーの時刻が一致した場合だけ再検証を許可する。
     */
    bool matchesPreviousTimes(const datetime &fromTimes[], const int fromCount) {
        if (ArraySize(fromTimes) != fromCount) {
            return false;
        }

        for (int i = 0; i < fromCount; i++) {
            if (fromTimes[i] != this.markerRates[i].time) {
                return false;
            }
        }

        return true;
    }

    /**
     * 指定範囲の価格を再取得し、成功した系列だけを保存する。
     */
    bool reloadRates(const MarkerSeriesState &fromCurrent, const ENUM_MARKER_SERIES_CHANGE fromChange) {
        datetime priorTimes[];
        bool verify = fromChange == markerSeriesExpired && this.capturePreviousTimes(priorTimes);

        this.markerRateCount = 0;
        int copied = CopyRates(fromCurrent.symbol, fromCurrent.period, fromCurrent.startTime,
            fromCurrent.endTime, this.markerRates);
        if (copied <= 0 || copied > ArraySize(this.markerRates)) {
            return false;
        }

        this.markerRateRefreshed = verify && this.matchesPreviousTimes(priorTimes, copied);
        this.markerRateAdvanced = fromChange == markerSeriesAdvanced
            && iTime(fromCurrent.symbol, fromCurrent.period, 1) == this.series.lastBar;
        this.markerRateOverlap = fromChange == markerSeriesOverlap;
        this.markerRateCount = copied;
        this.series = fromCurrent;

        return true;
    }

    /**
     * 昇順の価格配列から完全一致する足を二分探索する。
     */
    int findMarkerRateIndex(const datetime fromTime) {
        int left = 0;
        int right = this.markerRateCount - 1;
        while (left <= right) {
            int middle = left + (right - left) / 2;
            if (this.markerRates[middle].time == fromTime) {
                return middle;
            }
            if (this.markerRates[middle].time < fromTime) {
                left = middle + 1;
            } else {
                right = middle - 1;
            }
        }

        return -1;
    }
};

#endif // MSTNG_DRAW_MARKER_PRICE_CACHE_MQH
