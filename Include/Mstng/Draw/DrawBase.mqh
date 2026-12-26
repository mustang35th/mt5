//+------------------------------------------------------------------+
//|                                                     DrawBase.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Draw\Wave\ElliotEndpointTimeResolver.mqh>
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

    /**
     * 前回の描画で上位足の端点をすべて照合できた場合true。
     */
    bool hasResolvedEndpoints() const { return this.endpointsResolved; }

protected:
    /** 描画対象チャートの市場コンテキスト。 */
    MarketContext marketContext;

    /** 直近の端点検索が欠損なしで価格と時刻を特定できた場合true。 */
    bool datetimeMatched;

    /** 1点でも端点が未確定なら次回の描画で再照合する。 */
    bool endpointsResolved;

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
        this.endpointResolver.reset();
        this.endpointsResolved = true;
    }

    /**
     * 上位足で取得した価格が、現在足のどのバー時刻に対応するかを取得する。
     * 対象区間をまとめて取得し、同じ描画内では直前に取得できた端点時刻を再利用する。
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
        datetime resolved = this.endpointResolver.resolve(this.marketContext, this.logger, __FUNCTION__,
            this.datetimeMatched, fromTimeFrame, fromDatetime, fromRate, isBuy, isFrom);
        if (!this.datetimeMatched) {
            this.endpointsResolved = false;
        }

        return resolved;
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
    /** 現在の描画で使用する上位足の端点検索。 */
    ElliotEndpointTimeResolver endpointResolver;
};
