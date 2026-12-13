//+------------------------------------------------------------------+
//|                                                     DrawBase.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Util\UtilAll.mqh>

/**
 * 描画クラス共通の基底クラス。
 *
 * 時間軸変換や価格一致判定など、描画処理で共通的に使う補助処理を提供する。
 */
class DrawBase {
public:

    /**
     * デフォルトコンテキスト（シンボル/足）で初期化する。
     */
    DrawBase() {
        MarketContext context(_Symbol, (ENUM_TIMEFRAMES)_Period);
        this.initializeMarketContext(context);
    }

    /**
     * 市場コンテキストを指定して初期化する。
     *
     * @param fromMarketContext 描画対象の市場コンテキスト
     */
    DrawBase(MarketContext &fromMarketContext) {
        this.initializeMarketContext(fromMarketContext);
    }

    /**
     * デストラクタ。
     */
    ~DrawBase() {
    }

    /**
     * 描画対象の市場コンテキストを設定する。
     *
     * @param fromMarketContext 描画対象の市場コンテキスト
     */
    void setMarketContext(MarketContext &fromMarketContext) {
        this.initializeMarketContext(fromMarketContext);
    }

protected:
    /** 描画対象チャートの市場コンテキスト。 */
    MarketContext marketContext;

    /** 直近の端点検索が欠損なしで価格と時刻を特定できた場合true。 */
    bool datetimeMatched;

    /** 処理経過およびエラー出力用ロガー。 */
    Logger logger;

    /**
     * 描画対象の市場コンテキストを設定する。
     *
     * @param fromMarketContext 描画対象の市場コンテキスト
     */
    void initializeMarketContext(MarketContext &fromMarketContext) {
        this.marketContext = fromMarketContext;
        this.logger.setLevel(LOG_INFO);
        this.logger.setMarketContext(this.marketContext);
        this.datetimeCacheValid = false;
    }

    /**
     * 上位足で取得した価格が、現在足のどのバー時刻に対応するかを取得する。
     * 同じ描画内では、直前に取得できた端点時刻を再利用する。
     *
     * @param fromTimeFrame 元になった時間足
     * @param fromDatetime 元になったバー時刻
     * @param fromRate 元になった価格
     * @param isBuy 買い方向の場合true
     * @param isFrom 始点側の場合true
     * @return 対応する現在足バー時刻。見つからない場合はfromDatetimeを返す
     */
    datetime getDatetime(
        ENUM_TIMEFRAMES fromTimeFrame,
        datetime fromDatetime,
        double fromRate,
        bool isBuy,
        bool isFrom
    ) {
        this.datetimeMatched = false;
        ENUM_TIMEFRAMES currentTimeFrame = this.marketContext.timeFrame;

        int fromPeriodSeconds = PeriodSeconds(fromTimeFrame);
        int currentPeriodSeconds = PeriodSeconds(currentTimeFrame);

        if (currentPeriodSeconds <= 0) {
            this.logger.error(
                __FUNCTION__,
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
            this.logger.error(
                __FUNCTION__,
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
            this.datetimeMatched = true;

            return this.datetimeCacheResult;
        }

        int shift = iBarShift(this.marketContext.symbolName, currentTimeFrame, fromDatetime, false);

        if (shift < 0) {
            this.logger.error(
                __FUNCTION__,
                StringFormat(
                    "iBarShift failed. fromDatetime=%s err=%d",
                    TimeToString(fromDatetime, TIME_DATE | TIME_MINUTES | TIME_SECONDS),
                    GetLastError()
                )
            );

            return fromDatetime;
        }

        int endIndex = shift - count + 1;

        if (endIndex < 0) {
            endIndex = 0;
        }

        bool canCacheDatetime = true;

        for (int i = shift; i >= endIndex; i--) {
            double rate = 0.0;

            if (isHigh) {
                rate = iHigh(this.marketContext.symbolName, currentTimeFrame, i);
            } else {
                rate = iLow(this.marketContext.symbolName, currentTimeFrame, i);
            }

            if (rate == 0.0) {
                canCacheDatetime = false;
            }

            if (this.isSameRate(rate, fromRate, this.marketContext)) {
                datetime matchedDatetime = iTime(this.marketContext.symbolName, currentTimeFrame, i);

                if (canCacheDatetime && matchedDatetime > 0) {
                    this.datetimeCacheTimeFrame = fromTimeFrame;
                    this.datetimeCacheSourceTime = fromDatetime;
                    this.datetimeCacheRate = fromRate;
                    this.datetimeCacheIsHigh = isHigh;
                    this.datetimeCacheResult = matchedDatetime;
                    this.datetimeCacheValid = true;
                    this.datetimeMatched = true;
                }

                return matchedDatetime;
            }
        }

        return fromDatetime;
    }
    
    /**
     * 上昇波かどうかを判定する。
     *
     * @param rateFrom 始点価格
     * @param rateTo 終点価格
     * @return 上昇波の場合true
     */
    bool isBuy(double rateFrom, double rateTo) {
        if (rateFrom < rateTo) {
            return true;
        }

        return false;
    }

private:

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
     * @param fromMarketContext 比較対象の市場コンテキスト
     * @return 同一とみなせる場合true
     */
    bool isSameRate(double leftPrice, double rightPrice, MarketContext &fromMarketContext) {
        double point = fromMarketContext.getPoint();

        if (point <= 0.0) {
            return leftPrice == rightPrice;
        }

        if (MathAbs(leftPrice - rightPrice) < (point * 0.5)) {
            return true;
        }

        return false;
    }

};
