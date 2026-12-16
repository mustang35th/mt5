//+------------------------------------------------------------------+
//|                                                    TodayRate.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Util\PipConverter.mqh>
#include <Mstng\Util\RateUtil.mqh>
#include <Mstng\Util\Util.mqh>

/**
 * 現在のBid・Ask・スプレッドおよび当日の日足高値・安値を管理するクラス。
 */
class TodayRate {
public:
    /** 取得対象の市場コンテキスト。 */
    MarketContext marketContext;

    /** 現在のAsk価格。 */
    double ask;

    /** 現在のBid価格。 */
    double bid;

    /** スプレッド（pips）。 */
    double spread;

    /** 当日の日足高値。 */
    double high;

    /** 当日の日足安値。 */
    double low;

    /** 当日の日足高値・安値の差（pips）。 */
    int diff;

    /** 当日値幅を円換算した値。 */
    int diffJpy;
    
    /** Ask表示文字列。 */
    string askLabel;

    /** Bid表示文字列。 */
    string bidLabel;

    /** スプレッド表示文字列。 */
    string spreadLabel;

    /** 日足高値表示文字列。 */
    string highLabel;

    /** 日足安値表示文字列。 */
    string lowLabel;

    /** 日足値幅表示文字列。 */
    string diffLabel;

    /** 円換算値幅表示文字列。 */
    string diffJpyLabel;

    /**
     * デフォルトコンストラクタ。
     */
    TodayRate() {
        this.initializeValues();
    }
    
    /**
     * シンボル名を指定して現在値と当日値幅を取得する。
     *
     * @param fromSymbolName 取得対象のシンボル名。
     */
    TodayRate(string fromSymbolName) {
        this.initializeValues();

        this.update(fromSymbolName);
    }

    /**
     * 市場コンテキストを指定して現在値と当日値幅を取得する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     */
    TodayRate(MarketContext &fromMarketContext) {
        this.initializeValues();

        this.update(fromMarketContext);
    }

    /**
     * デストラクタ。
     */
    ~TodayRate() {
    }

    /**
     * 取得対象の市場コンテキストを設定する。
     *
     * このメソッドでは価格情報を取得しない。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     */
    void setMarketContext(MarketContext &fromMarketContext) {
        this.initializeMarketContext(fromMarketContext);
    }

    /**
     * 市場コンテキストを使用して最新値を取得する。
     *
     * 日足高値・安値はPERIOD_D1から取得する。
     * W1/MN1のテスターでは下位足参照を避けるため未取得状態とする。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     */
    void update(MarketContext &fromMarketContext) {
        this.initializeMarketContext(fromMarketContext);

        this.updateValues();
    }

    /**
     * 採用済みの同一気配からBid・Ask・Spreadを更新する。
     *
     * 観測用解析では価格を再取得しない。無効な気配・pip幅の場合は
     * 前回値を消去して失敗を返し、通常の価格取得へfallbackしない。
     * 気配時刻の利用可否は呼び出し側が元のMqlTickで管理する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     * @param fromQuoteTick 解析開始時に採用したBid・Askの一組。
     * @return 有効な同一気配から更新できた場合true。
     */
    bool update(
        MarketContext &fromMarketContext,
        const MqlTick &fromQuoteTick
    ) {
        this.initializeMarketContext(fromMarketContext);
        this.initializeValues();

        if (!MathIsValidNumber(fromQuoteTick.bid)
                || !MathIsValidNumber(fromQuoteTick.ask)
                || fromQuoteTick.bid == EMPTY_VALUE
                || fromQuoteTick.ask == EMPTY_VALUE
                || fromQuoteTick.bid <= 0.0
                || fromQuoteTick.ask <= 0.0
                || fromQuoteTick.ask < fromQuoteTick.bid) {
            return false;
        }

        double pipSize = RateUtil::getPoint(this.marketContext)
            * RateUtil::getPipInPoints(this.marketContext);
        if (!MathIsValidNumber(pipSize)
                || pipSize == EMPTY_VALUE
                || pipSize <= 0.0) {
            return false;
        }

        double spreadPips = NormalizeDouble(
            (fromQuoteTick.ask - fromQuoteTick.bid) / pipSize,
            ZigZagElliotAnalysisProfile::getPipsResultDigits()
        );
        if (!MathIsValidNumber(spreadPips)
                || spreadPips == EMPTY_VALUE
                || spreadPips < 0.0) {
            return false;
        }

        this.bid = fromQuoteTick.bid;
        this.ask = fromQuoteTick.ask;
        this.spread = spreadPips;

        this.updateDailyRangeAndLabels(this.marketContext.digits);

        return true;
    }

    /**
     * シンボル名を使用して最新値を再取得する。
     *
     * @param fromSymbolName 取得対象のシンボル名。
     */
    void update(string fromSymbolName) {
        MarketContext context(fromSymbolName, PERIOD_D1);

        this.update(context);
    }

    /**
     * 保持している価格情報を文字列化する。
     *
     * @return 価格情報文字列。
     */
    string toString() {
        string text = "";

        text += "\n";
        text += "    symbolName=" + this.marketContext.symbolName + "\n";

        text += "    ask=" + this.askLabel + "\n";
        text += "    bid=" + this.bidLabel + "\n";
        text += "    spread=" + this.spreadLabel + "\n";

        text += "    high=" + this.highLabel + "\n";
        text += "    low=" + this.lowLabel + "\n";
        text += "    diff=" + this.diffLabel + "\n";

        return text;
    }

private:
    /**
     * 保持している価格情報と表示文字列を初期化する。
     */
    void initializeValues() {
        this.ask = 0.0;
        this.bid = 0.0;
        this.spread = 0.0;

        this.askLabel = "";
        this.bidLabel = "";
        this.spreadLabel = "";

        this.clearDailyRange();
    }

    /**
     * 市場コンテキストを初期化する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     */
    void initializeMarketContext(MarketContext &fromMarketContext) {
        this.marketContext = fromMarketContext;
    }

    /**
     * 日足高値・安値を取得可能か判定する。
     *
     * W1/MN1のテスターでは下位足となるD1を参照しない。
     *
     * @return 日足高値・安値を取得可能な場合true。
     */
    bool canReadDailyRange() {
        bool isTester = Util::isStrategyTester();

        if (!isTester) {
            return true;
        }

        if (this.marketContext.timeFrame == PERIOD_W1
                || this.marketContext.timeFrame == PERIOD_MN1) {
            return false;
        }

        return true;
    }

    /**
     * 日足高値・安値と値幅を未取得状態へ戻す。
     */
    void clearDailyRange() {
        this.high = 0.0;
        this.low = 0.0;
        this.diff = 0;
        this.diffJpy = 0;

        this.highLabel = "";
        this.lowLabel = "";
        this.diffLabel = "";
        this.diffJpyLabel = "";
    }

    /**
     * 保持している市場コンテキストを使用して最新値とラベルを更新する。
     */
    void updateValues() {
        // シンボルが未選択の場合に備える
        SymbolSelect(this.marketContext.symbolName, true);

        int digits = this.marketContext.digits;

        // Ask/Bid
        double askLocal = 0.0;
        double bidLocal = 0.0;

        if (SymbolInfoDouble(this.marketContext.symbolName, SYMBOL_ASK, askLocal)) {
            this.ask = askLocal;
        }

        if (SymbolInfoDouble(this.marketContext.symbolName, SYMBOL_BID, bidLocal)) {
            this.bid = bidLocal;
        }

        // Spread（pips）
        this.spread = RateUtil::getDiffPips(this.bid, this.ask, this.marketContext);

        this.updateDailyRangeAndLabels(digits);
    }

    /**
     * Bid・Askを変更せず、当日値幅と表示ラベルを更新する。
     *
     * @param fromDigits 価格の表示桁数。
     */
    void updateDailyRangeAndLabels(const int fromDigits) {
        bool isDailyRangeAvailable = this.canReadDailyRange();

        if (isDailyRangeAvailable) {
            this.updateDailyRange();
        } else {
            this.clearDailyRange();
        }

        this.updateLabels(fromDigits, isDailyRangeAvailable);
    }

    /**
     * 日足の高値・安値と値幅を取得し、必要に応じて円換算する。
     *
     * 日足を参照できる場合だけ呼び出す。円換算に失敗した場合は前回の換算値を保持する。
     */
    void updateDailyRange() {
        // D1 高値/安値（当日バー：shift=0）
        this.high = iHigh(this.marketContext.symbolName, PERIOD_D1, 0);
        this.low  = iLow(this.marketContext.symbolName, PERIOD_D1, 0);

        // Diff（pips、int）
        double diffPips = RateUtil::getDiffPips(this.low, this.high, this.marketContext);
        this.diff = (int)MathRound(diffPips);

        if (!this.marketContext.isJpy()) {
            double jpyAmount = 0.0;

            if (PipConverter::tryConvertPipsToJpy(this.marketContext, this.diff, 100, jpyAmount)) {
                this.diffJpy = (int)MathRound(jpyAmount);
            }
        }
    }

    /**
     * 保持している価格情報から表示ラベルを生成する。
     *
     * @param fromDigits 価格の表示桁数。
     * @param fromDailyRangeAvailable 日足を参照可能で、値幅を更新した場合true。
     */
    void updateLabels(const int fromDigits, const bool fromDailyRangeAvailable) {
        // ラベル作成
        this.askLabel = DoubleToString(this.ask, fromDigits);
        this.bidLabel = DoubleToString(this.bid, fromDigits);
        this.spreadLabel = DoubleToString(this.spread, 1);

        if (fromDailyRangeAvailable) {
            this.highLabel = DoubleToString(this.high, fromDigits);
            this.lowLabel = DoubleToString(this.low, fromDigits);
            this.diffLabel = IntegerToString(this.diff);
            this.diffJpyLabel = IntegerToString(this.diffJpy);
        }
    }

};


