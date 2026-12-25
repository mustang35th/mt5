//+------------------------------------------------------------------+
//|                                                       Ema200.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_EMA200_MQH
#define MSTNG_EMA200_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Log\Logger.mqh>
#include <Mstng\Oscillator\Ema200HandlePool.mqh>
#include <Mstng\Oscillator\OscillatorHistory.mqh>
#include <Mstng\Util\StringUtil.mqh>
#include <Mstng\Util\UtilAll.mqh>

/**
 * EMA200と確定足Closeの位置関係です。
 */
enum ENUM_EMA200_POSITION {
    /** 未判定。 */
    EMA200_POSITION_NONE = 0,

    /** Close1がEMA200[1]より上。 */
    EMA200_POSITION_ABOVE = 1,

    /** Close1がEMA200[1]より下。 */
    EMA200_POSITION_BELOW = -1,

    /** Close1とEMA200[1]が同値。 */
    EMA200_POSITION_EQUAL = 2
};

/**
 * EMA200の傾き方向です。
 */
enum ENUM_EMA200_SLOPE_DIRECTION {
    /** 未判定、または横ばい。 */
    EMA200_SLOPE_NONE = 0,

    /** 上向き。 */
    EMA200_SLOPE_UP = 1,

    /** 下向き。 */
    EMA200_SLOPE_DOWN = -1
};

/**
 * EMA200状態管理クラス。
 *
 * 管理対象:
 * 1. Close1 が EMA200 の上か下か
 * 2. EMA200[1] と EMA200[3] の傾き
 * 3. EMA200 の直近2回の上昇/下降回数
 * 4. 直近2回の連続方向によるBUY/SELLラベル
 */
class Ema200 {
public:
    /** 分析対象の市場コンテキスト。 */
    MarketContext marketContext;

    /** 確定足終値。 */
    double close1;

    /** EMA200[1]。 */
    double ema200Shift1;

    /** 比較対象EMA200。標準はEMA200[3]。 */
    double ema200Compare;

    /** EMA200[1] - EMA200[compareBarIndex] のpips。 */
    double slopePips;

    /** Close1 - EMA200[1] のpips。 */
    double closeEma200DiffPips;

    /** Close1 と EMA200[1] の位置関係。 */
    ENUM_EMA200_POSITION closePosition;

    /** EMA200の傾き方向。 */
    ENUM_EMA200_SLOPE_DIRECTION slopeDirection;

    /** EMA200上昇回数。 */
    int upCount;

    /** EMA200下降回数。 */
    int downCount;

    /** 上昇優勢なら正、下降優勢なら負、同数なら0。 */
    int trendCount;

    /** BUY方向判定。 */
    bool isBuy;

    /** SELL方向判定。 */
    bool isSell;

    /** BUY / SELL / NONE の表示用ラベル。 */
    string buySellLabel;

    /** EMA200 + 時間足 + BUY/SELL/NONE の表示用ラベル。 */
    string textLabel;

    /** BUY/SELL時だけ表示するラベル。NONE時は空文字。 */
    string signalTextLabel;

    /**
     * コンストラクタ
     */
    Ema200() {
        this.logger.setLevel(LOG_INFO);
        this.ema200HandlePool = NULL;
        this.ema200Handle = INVALID_HANDLE;
        this.isInitialized = false;
        this.resetValues();
    }

    /**
     * 市場コンテキストを指定して初期化する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     */
    Ema200(MarketContext &fromMarketContext) {
        this.logger.setLevel(LOG_INFO);
        this.ema200HandlePool = NULL;
        this.ema200Handle = INVALID_HANDLE;
        this.isInitialized = false;
        this.resetValues();
        this.initializeMarketContext(fromMarketContext);
    }

    /**
     * コンストラクタ
     *
     * @param fromEma200HandlePool EMA200ハンドルプール。
     */
    Ema200(Ema200HandlePool *fromEma200HandlePool) {
        this.logger.setLevel(LOG_INFO);
        this.ema200HandlePool = fromEma200HandlePool;
        this.ema200Handle = INVALID_HANDLE;
        this.isInitialized = false;
        this.resetValues();
    }

    /**
     * 市場コンテキストとEMA200ハンドルプールを指定して初期化する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     * @param fromEma200HandlePool EMA200ハンドルプール。
     */
    Ema200(MarketContext &fromMarketContext, Ema200HandlePool *fromEma200HandlePool) {
        this.logger.setLevel(LOG_INFO);
        this.ema200HandlePool = fromEma200HandlePool;
        this.ema200Handle = INVALID_HANDLE;
        this.isInitialized = false;
        this.resetValues();
        this.initializeMarketContext(fromMarketContext);
    }

    /**
     * デストラクタ
     */
    ~Ema200() {
        if (this.ema200HandlePool == NULL) {
            this.releaseHandle();
        } else {
            this.ema200Handle = INVALID_HANDLE;
        }
    }

    /**
     * EMA200ハンドルプールを設定する。
     *
     * @param fromEma200HandlePool EMA200ハンドルプール。
     */
    void setEma200HandlePool(Ema200HandlePool *fromEma200HandlePool) {
        if (this.ema200HandlePool == NULL) {
            this.releaseHandle();
        }

        this.ema200HandlePool = fromEma200HandlePool;
        this.ema200Handle = INVALID_HANDLE;
        this.isInitialized = false;
    }

    /**
     * 分析対象の市場コンテキストを設定する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     */
    void setMarketContext(MarketContext &fromMarketContext) {
        this.initializeMarketContext(fromMarketContext);
    }

    /**
     * ハンドル所有権を共有せず、分析済みの値だけを複製する。
     *
     * コピー先が所有する既存ハンドルは解放し、外部プールの借用は解除する。
     * コピー元のハンドルとプールは変更せず、コピー先は未初期化状態とする。
     *
     * @param fromOriginal 複製する分析済みEMA200状態。
     */
    void copySnapshotFrom(Ema200 &fromOriginal) {
        if (GetPointer(fromOriginal) == GetPointer(this)) {
            return;
        }

        this.setEma200HandlePool(NULL);
        this.setMarketContext(fromOriginal.marketContext);
        this.close1 = fromOriginal.close1;
        this.ema200Shift1 = fromOriginal.ema200Shift1;
        this.ema200Compare = fromOriginal.ema200Compare;
        this.slopePips = fromOriginal.slopePips;
        this.closeEma200DiffPips = fromOriginal.closeEma200DiffPips;
        this.closePosition = fromOriginal.closePosition;
        this.slopeDirection = fromOriginal.slopeDirection;
        this.upCount = fromOriginal.upCount;
        this.downCount = fromOriginal.downCount;
        this.trendCount = fromOriginal.trendCount;
        this.isBuy = fromOriginal.isBuy;
        this.isSell = fromOriginal.isSell;
        this.buySellLabel = fromOriginal.buySellLabel;
        this.textLabel = fromOriginal.textLabel;
        this.signalTextLabel = fromOriginal.signalTextLabel;
    }

    /**
     * EMA200状態を更新する。
     *
     * @param fromSymbolName シンボル名。
     * @param fromTimeFrame 時間足。
     * @param fromCompareBarIndex 傾き比較足。標準は3でEMA200[1]とEMA200[3]を比較する。
     * @param fromCountBars 連続方向を判定する回数。標準は2でEMA200[1]からEMA200[3]までを比較する。
     * @param fromMinSlopePips 最低傾きpips。この値未満は横ばい扱い。
     * @param fromCloseShift 終値およびEMAの基準shift。
     * @return 更新できた場合は true。
     */
    bool update(
        string fromSymbolName,
        ENUM_TIMEFRAMES fromTimeFrame,
        int fromCompareBarIndex = 3,
        int fromCountBars = 2,
        double fromMinSlopePips = 0.0,
        int fromCloseShift = 1
    ) {
        MarketContext context(fromSymbolName, fromTimeFrame);

        return this.update(
            context,
            fromCompareBarIndex,
            fromCountBars,
            fromMinSlopePips,
            fromCloseShift
        );
    }

    /**
     * 市場コンテキストを指定してEMA200状態を更新する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     * @param fromCompareBarIndex 傾き比較足。標準は3でEMA200[1]とEMA200[3]を比較する。
     * @param fromCountBars 連続方向を判定する回数。標準は2でEMA200[1]からEMA200[3]までを比較する。
     * @param fromMinSlopePips 最低傾きpips。この値未満は横ばい扱い。
     * @param fromCloseShift 終値およびEMAの基準shift。
     * @param fromAvailableBars 同一更新内の履歴本数。省略時は対象の履歴本数を取得する。
     * @return 更新できた場合は true。
     */
    bool update(
        MarketContext &fromMarketContext,
        int fromCompareBarIndex = 3,
        int fromCountBars = 2,
        double fromMinSlopePips = 0.0,
        int fromCloseShift = 1,
        const int fromAvailableBars = -1
    ) {
        MqlRates empty[];

        return this.update(fromMarketContext, fromCompareBarIndex, fromCountBars, fromMinSlopePips,
            fromCloseShift, fromAvailableBars, empty);
    }

    /**
     * 同じ銘柄・時間足の分析で取得したOHLCを使い、EMA200状態を更新する。
     * OHLCはこの呼び出しに限り参照し、次の分析には持ち越さない。
     */
    bool update(
        MarketContext &fromMarketContext,
        int fromCompareBarIndex,
        int fromCountBars,
        double fromMinSlopePips,
        int fromCloseShift,
        const int fromAvailableBars,
        const MqlRates &fromRates[]
    ) {
        this.resetValues();
        this.initializeMarketContext(fromMarketContext);

        if (fromCloseShift < 0
                || fromCompareBarIndex <= fromCloseShift) {
            this.logger.error(__FUNCTION__, StringFormat("invalid compareBarIndex=%d", fromCompareBarIndex));

            return false;
        }

        if (fromCountBars <= 0) {
            this.logger.error(__FUNCTION__, StringFormat("invalid countBars=%d", fromCountBars));

            return false;
        }

        if (!this.ensureInitialized(this.marketContext)) {
            this.logger.error(__FUNCTION__, "initialize failed.");

            return false;
        }

        int maxShift = fromCompareBarIndex;
        int countMaxShift = fromCloseShift + fromCountBars;

        if (countMaxShift > maxShift) {
            maxShift = countMaxShift;
        }

        double emaBuffer[];

        if (!this.copyEmaValues(maxShift, emaBuffer, fromAvailableBars)) {
            this.logger.error(__FUNCTION__, "copyEmaValues failed.");

            return false;
        }

        double closeValue = 0.0;

        if (!this.resolveCloseValue(fromCloseShift, fromAvailableBars, fromRates, closeValue)) {
            this.logger.error(__FUNCTION__, "getCloseValue failed.");

            return false;
        }

        this.close1 = closeValue;
        this.ema200Shift1 = emaBuffer[fromCloseShift];
        this.ema200Compare = emaBuffer[fromCompareBarIndex];
        this.slopePips = this.convertPriceDifferenceToPips(
            this.marketContext,
            this.ema200Shift1 - this.ema200Compare
        );
        this.closeEma200DiffPips = this.convertPriceDifferenceToPips(
            this.marketContext,
            this.close1 - this.ema200Shift1
        );
        this.closePosition = this.determineClosePosition(this.close1, this.ema200Shift1);
        this.slopeDirection = this.determineSlopeDirection(this.slopePips, fromMinSlopePips);

        this.setUpDownCount(
            emaBuffer,
            fromCloseShift,
            fromCountBars,
            this.upCount,
            this.downCount
        );
        this.trendCount = this.determineTrendCount(this.upCount, this.downCount);
        this.setBuySell(fromCountBars);

        this.setTextLabels();

        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(
                __FUNCTION__,
                StringFormat(
                    "symbol=%s timeFrame=%s close1=%.8f ema200Shift1=%.8f ema200Compare=%.8f slopePips=%.2f closeEma200DiffPips=%.1f closePosition=%s slopeDirection=%s upCount=%d downCount=%d trendCount=%s isBuy=%s isSell=%s buySellLabel=%s textLabel=%s",
                    this.marketContext.symbolName,
                    this.marketContext.timeFrameLabel,
                    this.close1,
                    this.ema200Shift1,
                    this.ema200Compare,
                    this.slopePips,
                    this.closeEma200DiffPips,
                    this.convertClosePositionText(this.closePosition),
                    this.convertSlopeDirectionText(this.slopeDirection),
                    this.upCount,
                    this.downCount,
                    StringUtil::addSign(this.trendCount),
                    this.convertBoolText(this.isBuy),
                    this.convertBoolText(this.isSell),
                    this.buySellLabel,
                    this.textLabel
                )
            );
        }

        return true;
    }

    /**
     * Close1 が EMA200[1] より上かを判定する。
     *
     * @return 上の場合は true。
     */
    bool isClose1AboveEma200() {
        return this.closePosition == EMA200_POSITION_ABOVE;
    }

    /**
     * Close1 が EMA200[1] より下かを判定する。
     *
     * @return 下の場合は true。
     */
    bool isClose1BelowEma200() {
        return this.closePosition == EMA200_POSITION_BELOW;
    }

    /**
     * EMA200が上向きかを判定する。
     *
     * @return 上向きの場合は true。
     */
    bool isUpSlope() {
        return this.slopeDirection == EMA200_SLOPE_UP;
    }

    /**
     * EMA200が下向きかを判定する。
     *
     * @return 下向きの場合は true。
     */
    bool isDownSlope() {
        return this.slopeDirection == EMA200_SLOPE_DOWN;
    }

    /**
     * EMA200値を取得する。
     *
     * @param fromSymbolName シンボル名。
     * @param fromTimeFrame 時間足。
     * @param fromShiftValue シフト。
     * @param ema200Value EMA200値。
     * @return 取得できた場合は true。
     */
    bool getEmaValue(
        string fromSymbolName,
        ENUM_TIMEFRAMES fromTimeFrame,
        int fromShiftValue,
        double &ema200Value
    ) {
        MarketContext context(fromSymbolName, fromTimeFrame);

        return this.getEmaValue(context, fromShiftValue, ema200Value);
    }

    /**
     * 市場コンテキストを使用してEMA200値を取得する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     * @param fromShiftValue シフト。
     * @param ema200Value EMA200値。
     * @return 取得できた場合は true。
     */
    bool getEmaValue(
        MarketContext &fromMarketContext,
        int fromShiftValue,
        double &ema200Value
    ) {
        this.initializeMarketContext(fromMarketContext);
        ema200Value = 0.0;

        if (fromShiftValue < 0) {
            this.logger.error(__FUNCTION__, StringFormat("invalid shift=%d", fromShiftValue));

            return false;
        }

        if (!this.ensureInitialized(fromMarketContext)) {
            this.logger.error(__FUNCTION__, "initialize failed.");

            return false;
        }

        int bars = Bars(fromMarketContext.symbolName, fromMarketContext.timeFrame);

        if (bars <= fromShiftValue) {
            this.logger.error(__FUNCTION__, StringFormat("not enough bars. bars=%d shift=%d", bars, fromShiftValue));

            return false;
        }

        double emaBuffer[];
        ArraySetAsSeries(emaBuffer, true);

        ResetLastError();

        int copied = CopyBuffer(this.ema200Handle, 0, fromShiftValue, 1, emaBuffer);

        if (copied <= 0) {
            this.logger.error(__FUNCTION__, StringFormat("CopyBuffer error. copied=%d code=%d", copied, GetLastError()));

            return false;
        }

        ema200Value = emaBuffer[0];

        return true;
    }

    /**
     * Close1のEMA200位置を取得する。
     *
     * 戻り値は ABOVE=1、BELOW=-1、EQUAL=2、NONE=0 です。
     *
     * @param fromSymbolName シンボル名。
     * @param fromTimeFrame 時間足。
     * @param position 位置関係。
     * @return 取得できた場合は true。
     */
    bool getClosePosition(string fromSymbolName, ENUM_TIMEFRAMES fromTimeFrame, ENUM_EMA200_POSITION &position) {
        MarketContext context(fromSymbolName, fromTimeFrame);

        return this.getClosePosition(context, position);
    }

    /**
     * 市場コンテキストを使用してClose1のEMA200位置を取得する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     * @param position 位置関係。
     * @return 取得できた場合は true。
     */
    bool getClosePosition(MarketContext &fromMarketContext, ENUM_EMA200_POSITION &position) {
        position = EMA200_POSITION_NONE;

        double emaValue = 0.0;
        double closeValue = 0.0;

        if (!this.getEmaValue(fromMarketContext, 1, emaValue)) {
            return false;
        }

        if (!this.getCloseValue(fromMarketContext, 1, closeValue)) {
            return false;
        }

        position = this.determineClosePosition(closeValue, emaValue);

        return true;
    }

    /**
     * EMA200[1]と指定過去足の傾きをpipsで取得する。
     *
     * 正の値は上向き、負の値は下向きです。
     *
     * @param fromSymbolName シンボル名。
     * @param fromTimeFrame 時間足。
     * @param fromCompareBarIndex 比較する過去足。
     * @param value 傾きpips。
     * @return 取得できた場合は true。
     */
    bool getSlopePips(
        string fromSymbolName,
        ENUM_TIMEFRAMES fromTimeFrame,
        int fromCompareBarIndex,
        double &value
    ) {
        MarketContext context(fromSymbolName, fromTimeFrame);

        return this.getSlopePips(context, fromCompareBarIndex, value);
    }

    /**
     * 市場コンテキストを使用してEMA200の傾きをpipsで取得する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     * @param fromCompareBarIndex 比較する過去足。
     * @param value 傾きpips。
     * @return 取得できた場合は true。
     */
    bool getSlopePips(
        MarketContext &fromMarketContext,
        int fromCompareBarIndex,
        double &value
    ) {
        value = 0.0;

        if (fromCompareBarIndex <= 1) {
            this.logger.error(__FUNCTION__, StringFormat("invalid compareBarIndex=%d", fromCompareBarIndex));

            return false;
        }

        double emaShift1Value = 0.0;
        double emaCompareValue = 0.0;

        if (!this.getEmaValue(fromMarketContext, 1, emaShift1Value)) {
            return false;
        }

        if (!this.getEmaValue(fromMarketContext, fromCompareBarIndex, emaCompareValue)) {
            return false;
        }

        value = this.convertPriceDifferenceToPips(
            fromMarketContext,
            emaShift1Value - emaCompareValue
        );

        return true;
    }

    /**
     * EMA200の傾き方向を取得する。
     *
     * @param fromSymbolName シンボル名。
     * @param fromTimeFrame 時間足。
     * @param fromCompareBarIndex 比較する過去足。
     * @param fromMinSlopePips 最低傾きpips。
     * @param direction 傾き方向。
     * @return 取得できた場合は true。
     */
    bool getSlopeDirection(
        string fromSymbolName,
        ENUM_TIMEFRAMES fromTimeFrame,
        int fromCompareBarIndex,
        double fromMinSlopePips,
        ENUM_EMA200_SLOPE_DIRECTION &direction
    ) {
        MarketContext context(fromSymbolName, fromTimeFrame);

        return this.getSlopeDirection(
            context,
            fromCompareBarIndex,
            fromMinSlopePips,
            direction
        );
    }

    /**
     * 市場コンテキストを使用してEMA200の傾き方向を取得する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     * @param fromCompareBarIndex 比較する過去足。
     * @param fromMinSlopePips 最低傾きpips。
     * @param direction 傾き方向。
     * @return 取得できた場合は true。
     */
    bool getSlopeDirection(
        MarketContext &fromMarketContext,
        int fromCompareBarIndex,
        double fromMinSlopePips,
        ENUM_EMA200_SLOPE_DIRECTION &direction
    ) {
        direction = EMA200_SLOPE_NONE;

        double value = 0.0;

        if (!this.getSlopePips(fromMarketContext, fromCompareBarIndex, value)) {
            return false;
        }

        direction = this.determineSlopeDirection(value, fromMinSlopePips);

        return true;
    }

    /**
     * EMA200の上昇/下降回数を取得する。
     *
     * @param fromSymbolName シンボル名。
     * @param fromTimeFrame 時間足。
     * @param fromStartBarIndex 開始足。通常は1。
     * @param fromCountBars 判定本数。
     * @param fromUpCount 上昇回数。
     * @param fromDownCount 下降回数。
     * @return 取得できた場合は true。
     */
    bool getUpDownCount(
        string fromSymbolName,
        ENUM_TIMEFRAMES fromTimeFrame,
        int fromStartBarIndex,
        int fromCountBars,
        int &fromUpCount,
        int &fromDownCount
    ) {
        MarketContext context(fromSymbolName, fromTimeFrame);

        return this.getUpDownCount(
            context,
            fromStartBarIndex,
            fromCountBars,
            fromUpCount,
            fromDownCount
        );
    }

    /**
     * 市場コンテキストを使用してEMA200の上昇・下降回数を取得する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     * @param fromStartBarIndex 開始足。
     * @param fromCountBars 判定本数。
     * @param fromUpCount 上昇回数。
     * @param fromDownCount 下降回数。
     * @return 取得できた場合は true。
     */
    bool getUpDownCount(
        MarketContext &fromMarketContext,
        int fromStartBarIndex,
        int fromCountBars,
        int &fromUpCount,
        int &fromDownCount
    ) {
        this.initializeMarketContext(fromMarketContext);
        fromUpCount = 0;
        fromDownCount = 0;

        if (fromStartBarIndex < 0) {
            this.logger.error(__FUNCTION__, StringFormat("invalid startBarIndex=%d", fromStartBarIndex));

            return false;
        }

        if (fromCountBars <= 0) {
            this.logger.error(__FUNCTION__, StringFormat("invalid countBars=%d", fromCountBars));

            return false;
        }

        if (!this.ensureInitialized(fromMarketContext)) {
            this.logger.error(__FUNCTION__, "initialize failed.");

            return false;
        }

        int maxShift = fromStartBarIndex + fromCountBars;
        double emaBuffer[];

        if (!this.copyEmaValues(maxShift, emaBuffer)) {
            this.logger.error(__FUNCTION__, "copyEmaValues failed.");

            return false;
        }

        this.setUpDownCount(emaBuffer, fromStartBarIndex, fromCountBars, fromUpCount, fromDownCount);

        return true;
    }

    /**
     * Close位置関係テキストを取得する。
     *
     * @return ABOVE / BELOW / EQUAL / NONE。
     */
    string getClosePositionText() {
        return this.convertClosePositionText(this.closePosition);
    }

    /**
     * 傾き方向テキストを取得する。
     *
     * @return UP / DOWN / FLAT。
     */
    string getSlopeDirectionText() {
        return this.convertSlopeDirectionText(this.slopeDirection);
    }

    /**
     * BUY/SELL表示用ラベルを取得する。
     *
     * @return BUY / SELL / NONE。
     */
    string getBuySellLabel() {
        return this.buySellLabel;
    }

    /**
     * テキスト表示用ラベルを取得する。
     *
     * @return EMA200 M15 BUY など。
     */
    string getTextLabel() {
        return this.textLabel;
    }

    /**
     * BUY/SELL時だけ表示するテキストラベルを取得する。
     *
     * @return BUY/SELL時は EMA200 M15 BUY など、NONE時は空文字。
     */
    string getSignalTextLabel() {
        return this.signalTextLabel;
    }

    /**
     * テキスト表示用の簡易文字列を取得する。
     *
     * @return BUY/ABOVE/1.23456/+12.3p/3.25/UP/+3 など。
     */
    string getText() {
        string ema200Shift1Text = DoubleToString(this.ema200Shift1, this.marketContext.digits);
        string closeDiffPipsText = StringUtil::addSign(this.closeEma200DiffPips, 1);

        return StringFormat(
            "%s/%s/%s/%sp/%.2f/%s/%s",
            this.getBuySellLabel(),
            this.getClosePositionText(),
            ema200Shift1Text,
            closeDiffPipsText,
            this.slopePips,
            this.getSlopeDirectionText(),
            StringUtil::addSign(this.trendCount)
        );
    }

    /**
     * CSV文字列を取得する。
     *
     * @return CSV文字列。
     */
    string getCsv() {
        string close1Text = DoubleToString(this.close1, this.marketContext.digits);
        string ema200Shift1Text = DoubleToString(this.ema200Shift1, this.marketContext.digits);
        string ema200CompareText = DoubleToString(this.ema200Compare, this.marketContext.digits);

        return StringFormat(
            "%s,%s,%s,%s,%.2f,%s,%d,%d,%s,%s,%s",
            this.getClosePositionText(),
            close1Text,
            ema200Shift1Text,
            ema200CompareText,
            this.slopePips,
            this.getSlopeDirectionText(),
            this.upCount,
            this.downCount,
            StringUtil::addSign(this.trendCount),
            this.convertBoolText(this.isBuy),
            this.convertBoolText(this.isSell)
        );
    }

    /**
     * CSVヘッダーを取得する。
     *
     * @return CSVヘッダー。
     */
    static string getCsvHeader() {
        return "Ema200ClosePosition,Ema200Close1,Ema200Shift1,Ema200Compare,Ema200SlopePips,Ema200SlopeDirection,Ema200UpCount,Ema200DownCount,Ema200TrendCount,Ema200IsBuy,Ema200IsSell";
    }

    /**
     * 値をクリアする。
     */
    void clear() {
        this.resetValues();
    }

private:
    /** EMA200ハンドルに対応する市場コンテキスト。 */
    MarketContext handleMarketContext;

    /** EMA200ハンドル。 */
    int ema200Handle;

    /** EMA200ハンドルプール。 */
    Ema200HandlePool *ema200HandlePool;

    /** 初期化状態。 */
    bool isInitialized;

    /** ロガー。 */
    Logger logger;

    /**
     * 市場コンテキストと互換用フィールドを初期化する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     */
    void initializeMarketContext(MarketContext &fromMarketContext) {
        this.marketContext = fromMarketContext;

        // 既存利用箇所との互換性を維持する
        this.logger.setMarketContext(this.marketContext);
    }

    /**
     * 値を初期化する。
     */
    void resetValues() {
        MarketContext context;
        this.initializeMarketContext(context);
        this.close1 = 0.0;
        this.ema200Shift1 = 0.0;
        this.ema200Compare = 0.0;
        this.slopePips = 0.0;
        this.closeEma200DiffPips = 0.0;
        this.closePosition = EMA200_POSITION_NONE;
        this.slopeDirection = EMA200_SLOPE_NONE;
        this.upCount = 0;
        this.downCount = 0;
        this.trendCount = 0;
        this.isBuy = false;
        this.isSell = false;
        this.buySellLabel = "NONE";
        this.textLabel = "EMA200 NONE";
        this.signalTextLabel = "";
    }

    /**
     * EMA200ハンドルを初期化する。
     *
     * @param fromSymbolName シンボル名。
     * @param fromTimeFrame 時間足。
     * @return 初期化できた場合は true。
     */
    bool ensureInitialized(string fromSymbolName, ENUM_TIMEFRAMES fromTimeFrame) {
        MarketContext context(fromSymbolName, fromTimeFrame);

        return this.ensureInitialized(context);
    }

    /**
     * 市場コンテキストを使用してEMA200ハンドルを初期化する。
     *
     * @param fromMarketContext 分析対象の市場コンテキスト。
     * @return 初期化できた場合は true。
     */
    bool ensureInitialized(MarketContext &fromMarketContext) {
        if (this.ema200HandlePool != NULL) {
            this.ema200HandlePool.setParameters(
                ZigZagElliotAnalysisProfile::getEma200Period(),
                ZigZagElliotAnalysisProfile::getEma200MaMethod(),
                ZigZagElliotAnalysisProfile::getEma200AppliedPrice(),
                ZigZagElliotAnalysisProfile::getEma200MaShift()
            );
            this.ema200HandlePool.setTimeframesFromMn1To(fromMarketContext);

            int poolHandle = this.ema200HandlePool.getEma200Handle(fromMarketContext.timeFrame);

            if (poolHandle == INVALID_HANDLE) {
                this.logger.error(__FUNCTION__, StringFormat("handle pool error. ema200Handle=%d code=%d", poolHandle, GetLastError()));
                this.isInitialized = false;

                return false;
            }

            this.ema200Handle = poolHandle;
            this.handleMarketContext = fromMarketContext;
            this.isInitialized = true;

            return true;
        }

        bool needRecreate = false;

        if (!this.isInitialized) {
            needRecreate = true;
        } else {
            if (this.handleMarketContext.symbolName != fromMarketContext.symbolName) {
                needRecreate = true;
            }

            if (this.handleMarketContext.timeFrame != fromMarketContext.timeFrame) {
                needRecreate = true;
            }

            if (this.ema200Handle == INVALID_HANDLE) {
                needRecreate = true;
            }
        }

        if (!needRecreate) {
            return true;
        }

        this.releaseHandle();

        this.ema200Handle = iMA(
            fromMarketContext.symbolName,
            fromMarketContext.timeFrame,
            ZigZagElliotAnalysisProfile::getEma200Period(),
            ZigZagElliotAnalysisProfile::getEma200MaShift(),
            ZigZagElliotAnalysisProfile::getEma200MaMethod(),
            ZigZagElliotAnalysisProfile::getEma200AppliedPrice()
        );

        if (this.ema200Handle == INVALID_HANDLE) {
            this.logger.error(__FUNCTION__, StringFormat("iMA handle error. ema200Handle=%d code=%d", this.ema200Handle, GetLastError()));
            this.releaseHandle();
            this.isInitialized = false;

            return false;
        }

        this.handleMarketContext = fromMarketContext;
        this.isInitialized = true;

        return true;
    }

    /**
     * EMA200ハンドルを解放する。
     */
    void releaseHandle() {
        if (this.ema200HandlePool != NULL) {
            this.ema200Handle = INVALID_HANDLE;

            return;
        }

        if (this.ema200Handle == INVALID_HANDLE) {

            return;
        }

        IndicatorRelease(this.ema200Handle);
        this.ema200Handle = INVALID_HANDLE;
    }

    /**
     * EMA200値を0から指定shiftまで取得する。
     *
     * @param maxShift 最大shift。
     * @param emaBuffer EMA200配列。
     * @return 取得できた場合は true。
     */
    bool copyEmaValues(int maxShift, double &emaBuffer[], const int fromAvailableBars = -1) {
        if (maxShift < 0) {
            this.logger.error(__FUNCTION__, StringFormat("invalid maxShift=%d", maxShift));

            return false;
        }

        int bars = OscillatorHistory::resolveBars(this.handleMarketContext, fromAvailableBars);

        if (bars <= maxShift) {
            this.logger.error(__FUNCTION__, StringFormat("not enough bars. bars=%d maxShift=%d", bars, maxShift));

            return false;
        }

        int copyCount = maxShift + 1;
        ArraySetAsSeries(emaBuffer, true);

        ResetLastError();

        // 非ビジュアルのTesterでも計算が始まるよう、準備確認より先に取得を要求する。
        int copied = CopyBuffer(this.ema200Handle, 0, 0, copyCount, emaBuffer);

        if (copied != copyCount) {
            this.logger.error(__FUNCTION__, StringFormat("CopyBuffer error. copied=%d copyCount=%d code=%d", copied, copyCount, GetLastError()));

            return false;
        }

        for (int i = 0; i < copyCount; i++) {
            if (!MathIsValidNumber(emaBuffer[i]) || emaBuffer[i] == EMPTY_VALUE) {
                this.logger.error(__FUNCTION__, StringFormat("CopyBuffer returned invalid value. shift=%d", i));

                return false;
            }
        }

        return true;
    }

    /**
     * 直近確定足が分析開始時と同じ場合だけ終値を共有する。
     * 足の差し替えや単独更新では従来どおり指定シフトの終値を取得する。
     */
    bool resolveCloseValue(const int fromCloseShift, const int fromAvailableBars,
            const MqlRates &fromRates[], double &closeValue) {
        if (fromCloseShift == 1 && fromAvailableBars > 1
                && ArraySize(fromRates) >= 2 && ArrayGetAsSeries(fromRates)
                && fromRates[0].time > fromRates[1].time && fromRates[1].time > 0
                && MathIsValidNumber(fromRates[1].close) && fromRates[1].close != EMPTY_VALUE
                && fromRates[1].close > 0.0
                && fromRates[1].time == iTime(this.marketContext.symbolName, this.marketContext.timeFrame, 1)) {
            closeValue = fromRates[1].close;

            return true;
        }

        return this.getCloseValue(this.marketContext, fromCloseShift, closeValue, fromAvailableBars);
    }

    /**
     * 終値を取得する。
     *
     * @param fromSymbolName シンボル名。
     * @param fromTimeFrame 時間足。
     * @param fromShiftValue シフト。
     * @param closeValue 終値。
     * @return 取得できた場合は true。
     */
    bool getCloseValue(
        string fromSymbolName,
        ENUM_TIMEFRAMES fromTimeFrame,
        int fromShiftValue,
        double &closeValue
    ) {
        MarketContext context(fromSymbolName, fromTimeFrame);

        return this.getCloseValue(context, fromShiftValue, closeValue);
    }

    /**
     * 市場コンテキストを使用して終値を取得する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     * @param fromShiftValue シフト。
     * @param closeValue 終値。
     * @return 取得できた場合は true。
     */
    bool getCloseValue(
        MarketContext &fromMarketContext,
        int fromShiftValue,
        double &closeValue,
        const int fromAvailableBars = -1
    ) {
        closeValue = 0.0;

        if (fromShiftValue < 0) {
            this.logger.error(__FUNCTION__, StringFormat("invalid shift=%d", fromShiftValue));

            return false;
        }

        int bars = OscillatorHistory::resolveBars(fromMarketContext, fromAvailableBars);

        if (bars <= fromShiftValue) {
            this.logger.error(__FUNCTION__, StringFormat("not enough bars. bars=%d shift=%d", bars, fromShiftValue));

            return false;
        }

        double closeBuffer[];
        ArraySetAsSeries(closeBuffer, true);

        ResetLastError();

        int copied = CopyClose(
            fromMarketContext.symbolName,
            fromMarketContext.timeFrame,
            fromShiftValue,
            1,
            closeBuffer
        );

        if (copied <= 0) {
            this.logger.error(__FUNCTION__, StringFormat("CopyClose error. copied=%d code=%d", copied, GetLastError()));

            return false;
        }

        closeValue = closeBuffer[0];

        return true;
    }

    /**
     * CloseとEMA200の位置関係を判定する。
     *
     * @param closeValue Close値。
     * @param emaValue EMA200値。
     * @return 位置関係。
     */
    ENUM_EMA200_POSITION determineClosePosition(double closeValue, double emaValue) {
        if (closeValue > emaValue) {
            return EMA200_POSITION_ABOVE;
        }

        if (closeValue < emaValue) {
            return EMA200_POSITION_BELOW;
        }

        return EMA200_POSITION_EQUAL;
    }

    /**
     * 傾き方向を判定する。
     *
     * @param fromSlopePips 傾きpips。
     * @param fromMinSlopePips 最低傾きpips。
     * @return 傾き方向。
     */
    ENUM_EMA200_SLOPE_DIRECTION determineSlopeDirection(double fromSlopePips, double fromMinSlopePips) {
        double minSlopePipsValue = fromMinSlopePips;

        if (minSlopePipsValue < 0.0) {
            minSlopePipsValue = MathAbs(minSlopePipsValue);
        }

        if (minSlopePipsValue <= 0.0) {
            if (fromSlopePips > 0.0) {
                return EMA200_SLOPE_UP;
            }

            if (fromSlopePips < 0.0) {
                return EMA200_SLOPE_DOWN;
            }

            return EMA200_SLOPE_NONE;
        }

        if (fromSlopePips >= minSlopePipsValue) {
            return EMA200_SLOPE_UP;
        }

        if (fromSlopePips <= 0.0 - minSlopePipsValue) {
            return EMA200_SLOPE_DOWN;
        }

        return EMA200_SLOPE_NONE;
    }

    /**
     * 上昇/下降回数を設定する。
     *
     * @param emaBuffer EMA200配列。
     * @param fromStartBarIndex 開始足。
     * @param fromCountBars 判定本数。
     * @param fromUpCount 上昇回数。
     * @param fromDownCount 下降回数。
     */
    void setUpDownCount(
        const double &emaBuffer[],
        int fromStartBarIndex,
        int fromCountBars,
        int &fromUpCount,
        int &fromDownCount
    ) {
        fromUpCount = 0;
        fromDownCount = 0;

        for (int i = fromStartBarIndex; i < fromStartBarIndex + fromCountBars; i++) {
            if (emaBuffer[i] > emaBuffer[i + 1]) {
                fromUpCount++;
            } else if (emaBuffer[i] < emaBuffer[i + 1]) {
                fromDownCount++;
            }
        }
    }

    /**
     * トレンドカウントを判定する。
     *
     * @param fromUpCount 上昇回数。
     * @param fromDownCount 下降回数。
     * @return 上昇優勢なら正、下降優勢なら負、同数なら0。
     */
    int determineTrendCount(int fromUpCount, int fromDownCount) {
        if (fromUpCount > fromDownCount) {
            return fromUpCount;
        }

        if (fromDownCount > fromUpCount) {
            return 0 - fromDownCount;
        }

        return 0;
    }

    /**
     * 全比較が同じ方向へ連続した場合にBUY/SELL方向を設定する。
     *
     * @param fromCountBars 連続方向の一致が必要な比較回数。
     */
    void setBuySell(const int fromCountBars) {
        this.isBuy = false;
        this.isSell = false;

        if (this.closePosition == EMA200_POSITION_ABOVE
            && this.slopeDirection == EMA200_SLOPE_UP
            && this.upCount == fromCountBars) {
            this.isBuy = true;

            return;
        }

        if (this.closePosition == EMA200_POSITION_BELOW
            && this.slopeDirection == EMA200_SLOPE_DOWN
            && this.downCount == fromCountBars) {
            this.isSell = true;

            return;
        }
    }

    /**
     * テキスト表示用ラベルを設定する。
     */
    void setTextLabels() {
        this.buySellLabel = "NONE";

        if (this.isBuy) {
            this.buySellLabel = "BUY";
        } else if (this.isSell) {
            this.buySellLabel = "SELL";
        }

        string labelTimeFrame = this.marketContext.timeFrameLabel;

        if (labelTimeFrame == "") {
            labelTimeFrame = TimeUtil::convertTimeFrameToString(this.marketContext.timeFrame);
        }

        if (labelTimeFrame == "") {
            this.textLabel = "EMA200 " + this.buySellLabel;
        } else {
            this.textLabel = "EMA200 " + labelTimeFrame + " " + this.buySellLabel;
        }

        this.signalTextLabel = "";

        if (this.isBuy || this.isSell) {
            this.signalTextLabel = this.textLabel;
        }
    }

    /**
     * 価格差をpipsへ変換する。
     *
     * @param fromMarketContext 変換対象の市場コンテキスト。
     * @param priceDifferenceValue 価格差。
     * @return pips値。
     */
    double convertPriceDifferenceToPips(
        MarketContext &fromMarketContext,
        double priceDifferenceValue
    ) {
        double pointPerPip = this.getPointPerPip(fromMarketContext);

        if (pointPerPip <= 0.0) {
            return 0.0;
        }

        return priceDifferenceValue / pointPerPip;
    }

    /**
     * 1pips相当の価格幅を取得する。
     *
     * @param fromMarketContext 変換対象の市場コンテキスト。
     * @return 1pips相当の価格幅。
     */
    double getPointPerPip(MarketContext &fromMarketContext) {
        double point = fromMarketContext.getPoint();

        return point * ZigZagElliotAnalysisProfile::getPipInPoints(
            fromMarketContext.digits
        );
    }

    /**
     * Close位置関係を文字列へ変換する。
     *
     * @param positionValue Close位置関係。
     * @return 文字列。
     */
    string convertClosePositionText(ENUM_EMA200_POSITION positionValue) {
        if (positionValue == EMA200_POSITION_ABOVE) {
            return "ABOVE";
        }

        if (positionValue == EMA200_POSITION_BELOW) {
            return "BELOW";
        }

        if (positionValue == EMA200_POSITION_EQUAL) {
            return "EQUAL";
        }

        return "NONE";
    }

    /**
     * 傾き方向を文字列へ変換する。
     *
     * @param directionValue 傾き方向。
     * @return 文字列。
     */
    string convertSlopeDirectionText(ENUM_EMA200_SLOPE_DIRECTION directionValue) {
        if (directionValue == EMA200_SLOPE_UP) {
            return "UP";
        }

        if (directionValue == EMA200_SLOPE_DOWN) {
            return "DOWN";
        }

        return "FLAT";
    }

    /**
     * boolを文字列へ変換する。
     *
     * @param value bool値。
     * @return true / false。
     */
    string convertBoolText(bool value) {
        if (value) {
            return "true";
        }

        return "false";
    }
};

#endif // MSTNG_EMA200_MQH
