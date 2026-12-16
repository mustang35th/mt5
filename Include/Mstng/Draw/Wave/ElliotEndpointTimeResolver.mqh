//+------------------------------------------------------------------+
//|                                   ElliotEndpointTimeResolver.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_DRAW_ELLIOT_ENDPOINT_TIME_RESOLVER_MQH
#define MSTNG_DRAW_ELLIOT_ENDPOINT_TIME_RESOLVER_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Log\Logger.mqh>

/**
 * 上位足のZigZag線と水平線の端点を現在足の時刻へ変換する。
 * 価格の照合結果と履歴不足の範囲は一回の描画内だけで共有する。
 */
class ElliotEndpointTimeResolver {
public:
    /**
     * 描画開始時に端点の照合状態を破棄する。取得用配列の領域は保持する。
     */
    void reset() {
        this.datetimeCacheValid = false;
        this.missingEndpointTime = 0;
        this.endpointFirstBar = 0;
        this.endpointHistoryEmpty = false;
    }

    /**
     * 上位足で取得した価格が、現在足のどのバー時刻に対応するかを取得する。
     * 対象区間をまとめて取得し、同じ描画内では直前に取得できた端点時刻を再利用する。
     *
     * @param fromContext 描画対象の銘柄と時間足
     * @param fromLogger 呼出元のロガー
     * @param fromMethod 呼出元のログ用メソッド名
     * @param fromMatched 欠損なしで端点を特定できた場合true
     * @param fromTimeFrame 元になった時間足
     * @param fromDatetime 元になったバー時刻
     * @param fromRate 元になった価格
     * @param isBuy 買い方向の場合true
     * @param isFrom 始点側の場合true
     * @return 対応する現在足バー時刻。見つからない場合はfromDatetimeを返す
     */
    datetime resolve(
        MarketContext &fromContext,
        Logger &fromLogger,
        const string fromMethod,
        bool &fromMatched,
        ENUM_TIMEFRAMES fromTimeFrame,
        datetime fromDatetime,
        double fromRate,
        bool isBuy,
        bool isFrom
    ) {
        fromMatched = false;
        ENUM_TIMEFRAMES currentTimeFrame = fromContext.timeFrame;

        int fromPeriodSeconds = PeriodSeconds(fromTimeFrame);
        int currentPeriodSeconds = PeriodSeconds(currentTimeFrame);

        if (currentPeriodSeconds <= 0) {
            fromLogger.error(
                fromMethod,
                StringFormat(
                    "invalid current period seconds. currentTimeFrame=%d currentPeriodSeconds=%d",
                    (int)currentTimeFrame,
                    currentPeriodSeconds
                )
            );

            return fromDatetime;
        }

        int count = fromPeriodSeconds / currentPeriodSeconds;

        if (count <= 0) {
            fromLogger.error(
                fromMethod,
                StringFormat(
                    "invalid count. fromTimeFrame=%d currentTimeFrame=%d count=%d",
                    (int)fromTimeFrame,
                    (int)currentTimeFrame,
                    count
                )
            );

            return fromDatetime;
        }

        bool isHigh = this.isTargetHigh(isBuy, isFrom);

        if (this.datetimeCacheValid
            && this.datetimeCacheTimeFrame == fromTimeFrame
            && this.datetimeCacheSourceTime == fromDatetime
            && this.datetimeCacheRate == fromRate
            && this.datetimeCacheIsHigh == isHigh) {
            fromMatched = true;

            return this.datetimeCacheResult;
        }

        // 履歴不足は今回の描画に限り再検索を省く。元時刻は照合成功として登録しない。
        if (fromDatetime > 0 && (this.endpointHistoryEmpty || fromDatetime < this.endpointFirstBar
                || fromDatetime == this.missingEndpointTime)) {
            return fromDatetime;
        }

        ResetLastError();
        int shift = iBarShift(fromContext.symbolName, currentTimeFrame, fromDatetime, false);
        if (shift < 0) {
            int errorCode = GetLastError();
            if (errorCode == ERR_HISTORY_NOT_FOUND && fromDatetime > 0
                    && !this.recordMissingEndpoint(fromContext, fromDatetime)) {
                return fromDatetime;
            }

            fromLogger.error(
                fromMethod,
                StringFormat(
                    "iBarShift failed. fromDatetime=%s err=%d",
                    TimeToString(fromDatetime, TIME_DATE | TIME_MINUTES | TIME_SECONDS),
                    errorCode
                )
            );

            return fromDatetime;
        }

        int endIndex = shift - count + 1;

        if (endIndex < 0) {
            endIndex = 0;
        }

        // CopyRatesの通常配列は古い足が先頭。部分取得時は添字を推定せず、従来のシフトで照合する。
        int required = shift - endIndex + 1;
        bool copied = CopyRates(fromContext.symbolName, currentTimeFrame, endIndex,
            required, this.endpointRates) == required;
        double point = fromContext.getPoint();
        bool canCacheDatetime = true;

        for (int i = 0; i < required; i++) {
            double rate = 0.0;
            if (copied) {
                if (isHigh) {
                    rate = this.endpointRates[i].high;
                } else {
                    rate = this.endpointRates[i].low;
                }
            } else if (isHigh) {
                rate = iHigh(fromContext.symbolName, currentTimeFrame, shift - i);
            } else {
                rate = iLow(fromContext.symbolName, currentTimeFrame, shift - i);
            }

            if (rate == 0.0) {
                canCacheDatetime = false;
            }

            if (this.isSameRate(rate, fromRate, point)) {
                datetime matchedDatetime = 0;
                if (copied) {
                    matchedDatetime = this.endpointRates[i].time;
                }
                if (matchedDatetime <= 0) {
                    matchedDatetime = iTime(fromContext.symbolName, currentTimeFrame, shift - i);
                }

                if (canCacheDatetime && matchedDatetime > 0) {
                    this.datetimeCacheTimeFrame = fromTimeFrame;
                    this.datetimeCacheSourceTime = fromDatetime;
                    this.datetimeCacheRate = fromRate;
                    this.datetimeCacheIsHigh = isHigh;
                    this.datetimeCacheResult = matchedDatetime;
                    this.datetimeCacheValid = true;
                    fromMatched = true;
                }

                return matchedDatetime;
            }
        }

        return fromDatetime;
    }

private:

    /** 端点検索の作業配列。領域だけを再利用し、形成中の足を含む価格は検索ごとに取得する。 */
    MqlRates endpointRates[];

    /** 今回の描画で直近に履歴不足となった端点の元時刻。未発生なら0。 */
    datetime missingEndpointTime;

    /** 履歴不足時に確認できた現在足系列の先頭時刻。不明なら0。 */
    datetime endpointFirstBar;

    /** 履歴不足時に現在足系列の本数も0だった場合true。 */
    bool endpointHistoryEmpty;

    /** 同じ描画内で取得できた直前の端点時刻を保持している場合true。 */
    bool datetimeCacheValid;

    /** 保持した端点の元時間足。 */
    ENUM_TIMEFRAMES datetimeCacheTimeFrame;

    /** 保持した端点の元バー時刻。 */
    datetime datetimeCacheSourceTime;

    /** 保持した端点の価格。 */
    double datetimeCacheRate;

    /** 保持した端点が高値検索の場合true。 */
    bool datetimeCacheIsHigh;

    /** 保持した端点に対応する現在足バー時刻。 */
    datetime datetimeCacheResult;

    /**
     * 最初の履歴不足時だけ現在足の範囲を確認する。先頭不明でも履歴があれば別時刻は検索する。
     *
     * @return この描画で最初の履歴不足をログに残す場合true
     */
    bool recordMissingEndpoint(const MarketContext &fromContext, const datetime fromDatetime) {
        bool firstFailure = this.missingEndpointTime == 0;
        this.missingEndpointTime = fromDatetime;
        if (!firstFailure) {
            return false;
        }

        this.endpointFirstBar = (datetime)SeriesInfoInteger(fromContext.symbolName,
            fromContext.timeFrame, SERIES_FIRSTDATE);
        if (this.endpointFirstBar <= 0) {
            this.endpointHistoryEmpty = Bars(fromContext.symbolName, fromContext.timeFrame) == 0;
        }

        return true;
    }

    /**
     * 対象とする価格が高値か安値かを判定する。
     *
     * 買い:
     * - 始点: 安値
     * - 終点: 高値
     *
     * 売り:
     * - 始点: 高値
     * - 終点: 安値
     *
     * @param isBuy 買い方向の場合true
     * @param isFrom 始点側の場合true
     * @return 高値を見る場合true、安値を見る場合false
     */
    bool isTargetHigh(bool isBuy, bool isFrom) {
        if (isBuy) {
            if (isFrom) {
                return false;
            }

            return true;
        }

        if (isFrom) {
            return true;
        }

        return false;
    }

    /**
     * 価格が同一とみなせるか判定する。
     *
     * @param leftPrice 比較対象1
     * @param rightPrice 比較対象2
     * @param fromPoint 対象銘柄のポイント幅
     * @return 同一とみなせる場合true
     */
    bool isSameRate(double leftPrice, double rightPrice, const double fromPoint) {
        if (fromPoint <= 0.0) {
            return leftPrice == rightPrice;
        }

        if (MathAbs(leftPrice - rightPrice) < (fromPoint * 0.5)) {
            return true;
        }

        return false;
    }
};

#endif
