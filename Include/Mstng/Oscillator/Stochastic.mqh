//+------------------------------------------------------------------+
//|                                                   Stochastic.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"

#ifndef __STOCHASTIC_MQH__
#define __STOCHASTIC_MQH__

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Elliot\Profile\ZigZagElliotAnalysisProfile.mqh>
#include <Mstng\Oscillator\StochasticHandlePool.mqh>
#include <Mstng\Util\UtilAll.mqh>

/**
 * ストキャスティクスのクロス継続を取得・判定するためのクラス。
 */
class Stochastic {
public:
    /** 取得対象の市場コンテキスト。 */
    MarketContext marketContext;

    /** 直近Main0値。 */
    double main0;

    /** 直近Signal値。 */
    double signal0;

    /**
     * Stochastic を生成する。
     */
    Stochastic() {
        this.logger.setLevel(LOG_INFO);
        this.stochasticHandlePool = NULL;
        this.handle = INVALID_HANDLE;
        this.main0 = 0.0;
        this.signal0 = 0.0;
    }

    /**
     * 市場コンテキストを指定して初期化する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     */
    Stochastic(MarketContext &fromMarketContext) {
        this.logger.setLevel(LOG_INFO);
        this.stochasticHandlePool = NULL;
        this.handle = INVALID_HANDLE;
        this.main0 = 0.0;
        this.signal0 = 0.0;
        this.initializeMarketContext(fromMarketContext);
    }

    /**
     * ストキャスティクスハンドルプールを指定して初期化する。
     *
     * @param fromStochasticHandlePool ストキャスティクスハンドルプール。
     */
    Stochastic(StochasticHandlePool *fromStochasticHandlePool) {
        this.logger.setLevel(LOG_INFO);
        this.stochasticHandlePool = fromStochasticHandlePool;
        this.handle = INVALID_HANDLE;
        this.main0 = 0.0;
        this.signal0 = 0.0;
    }

    /**
     * 市場コンテキストとストキャスティクスハンドルプールを指定して初期化する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     * @param fromStochasticHandlePool ストキャスティクスハンドルプール。
     */
    Stochastic(
        MarketContext &fromMarketContext,
        StochasticHandlePool *fromStochasticHandlePool
    ) {
        this.logger.setLevel(LOG_INFO);
        this.stochasticHandlePool = fromStochasticHandlePool;
        this.handle = INVALID_HANDLE;
        this.main0 = 0.0;
        this.signal0 = 0.0;
        this.initializeMarketContext(fromMarketContext);
    }

    /**
     * ストキャスティクスハンドルプールを差し替えます。
     *
     * @param fromStochasticHandlePool 置き換えるハンドルプール。
     */
    void setStochasticHandlePool(StochasticHandlePool *fromStochasticHandlePool) {
        this.stochasticHandlePool = fromStochasticHandlePool;
        this.handle = INVALID_HANDLE;
    }

    /**
     * 取得対象の市場コンテキストを設定する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     */
    void setMarketContext(MarketContext &fromMarketContext) {
        this.initializeMarketContext(fromMarketContext);
    }

    /**
     * デストラクタ。
     */
    ~Stochastic() {
        this.handle = INVALID_HANDLE;
        this.stochasticHandlePool = NULL;
    }

    /**
     * 文字列ベースでクロス継続数を取得する。
     *
     * @param symbol シンボル名。
     * @param period 時間足。
     * @return クロス継続数。
     */
    int getCrossCount(string symbol, ENUM_TIMEFRAMES period) {
        return this.getCrossCount(symbol, period, 0);
    }

    /**
     * 開始シフト付きでクロス継続数を取得する。
     *
     * @param symbol シンボル名。
     * @param period 時間足。
     * @param start 取得開始シフト。
     * @return クロス継続数。
     */
    int getCrossCount(string symbol, ENUM_TIMEFRAMES period, int start) {
        int count = 0;
        if (!this.getCrossCount(symbol, period, start, count)) {
            return 0;
        }

        return count;
    }

    /**
     * 文字列入力でクロス継続数を取得し、結果参照を受け取ります。
     *
     * @param symbol シンボル名。
     * @param period 時間足。
     * @param start 取得開始シフト。
     * @param count クロス継続数。
     * @return 取得できた場合は true。
     */
    bool getCrossCount(string symbol, ENUM_TIMEFRAMES period, int start, int &count) {
        MarketContext context(symbol, period);

        return this.getCrossCount(context, start, count);
    }

    /**
     * 市場コンテキストを使用してストキャスティクスのクロス継続数を取得する。
     * 16本・32本・上限の順に読み、反対方向を確認できた段階で確定する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     * @param start 取得開始シフト。
     * @param count クロス継続数。
     * @param fromAvailableBars 同一更新内の履歴本数。省略時は対象の履歴本数を取得する。
     * @return 取得に成功した場合は true。
     */
    bool getCrossCount(MarketContext &fromMarketContext, int start, int &count, const int fromAvailableBars = -1) {
        this.initializeMarketContext(fromMarketContext);

        bool debugOutputEnabled = this.logger.isDebugOutputEnabled();
        uint startCount = 0;
        if (debugOutputEnabled) {
            startCount = GetTickCount();
        }

        count = 0;
        int len = ZigZagElliotAnalysisProfile::getStochasticLookback();
        if (start < 0 || len <= 0) {
            return false;
        }

        if (!this.ensureInitialized(this.marketContext)) {
            this.logger.error(__FUNCTION__, "failed to initialize stochastic handle");

            return false;
        }

        int bars = fromAvailableBars;
        if (bars < 0) {
            bars = Bars(this.marketContext.symbolName, this.marketContext.timeFrame);
        }

        if (bars <= start) {
            this.logger.error(__FUNCTION__, StringFormat("not enough bars. bars=%d start=%d", bars, start));

            return false;
        }

        int barsToCopy = (int)MathMin(len + 1, bars - start);
        if (barsToCopy <= 0) {
            this.logger.error(__FUNCTION__, StringFormat("barsToCopy <= 0. barsToCopy=%d", barsToCopy));

            return false;
        }

        double mainBuffer[];
        double signalBuffer[];
        ArraySetAsSeries(mainBuffer, true);
        ArraySetAsSeries(signalBuffer, true);

        int copyBars = (int)MathMin(16, barsToCopy);
        while (true) {
            // 拡張時も同じ開始シフトから全範囲を読み直し、異なる時点の配列を継ぎ足さない。
            ResetLastError();
            int copiedMain = CopyBuffer(this.handle, 0, start, copyBars, mainBuffer);
            int copiedSignal = CopyBuffer(this.handle, 1, start, copyBars, signalBuffer);
            if (copiedMain != copyBars || copiedSignal != copyBars) {
                this.logger.error(__FUNCTION__, StringFormat(
                    "CopyBuffer error. requested=%d copiedMain=%d copiedSignal=%d code=%d",
                    copyBars, copiedMain, copiedSignal, GetLastError()));

                return false;
            }

            int maxCheck = (int)MathMin(len, copyBars);
            bool isPlus0 = this.isPlus(mainBuffer[0], signalBuffer[0]);
            int crossCount = 1;
            for (int i = 1; i < maxCheck; i++) {
                if (this.isPlus(mainBuffer[i], signalBuffer[i]) != isPlus0) {
                    break;
                }

                crossCount++;
            }

            if (crossCount < maxCheck || maxCheck >= len || copyBars >= barsToCopy) {
                if (!isPlus0) {
                    crossCount = -crossCount;
                }

                this.main0 = mainBuffer[0];
                this.signal0 = signalBuffer[0];
                count = crossCount;
                break;
            }

            if (copyBars < 32) {
                copyBars = (int)MathMin(32, barsToCopy);
            } else {
                copyBars = barsToCopy;
            }
        }

        if (debugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("count=%s elapsed=%d ms", StringUtil::addSign(count), GetTickCount() - startCount));
        }

        return true;
    }

    /**
     * 現在のMainとSignalだけを取得して方向を判定する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     * @param fromIsPlus MainがSignal以上の場合true。
     * @return 取得に成功した場合true。
     */
    bool getCurrentDirection(
        MarketContext &fromMarketContext,
        bool &fromIsPlus
    ) {
        return this.getDirection(fromMarketContext, 0, fromIsPlus);
    }

    /**
     * 指定シフトのMainとSignalを取得して方向を判定する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     * @param fromShift 参照シフト。
     * @param fromIsPlus MainがSignal以上の場合true。
     * @return 取得に成功した場合true。
     */
    bool getDirection(
        MarketContext &fromMarketContext,
        const int fromShift,
        bool &fromIsPlus
    ) {
        this.initializeMarketContext(fromMarketContext);
        this.main0 = 0.0;
        this.signal0 = 0.0;
        fromIsPlus = false;

        if (fromShift < 0) {
            return false;
        }

        if (!this.getMain(fromMarketContext, fromShift, this.main0)) {
            return false;
        }

        if (!this.getSignal(fromMarketContext, fromShift, this.signal0)) {
            return false;
        }

        fromIsPlus = this.isPlus(this.main0, this.signal0);

        return true;
    }

private:
    /**
     * 市場コンテキストとロガーを初期化する。
     *
     * @param fromMarketContext 取得対象の市場コンテキスト。
     */
    void initializeMarketContext(MarketContext &fromMarketContext) {
        this.marketContext = fromMarketContext;
        this.logger.setMarketContext(this.marketContext);
    }

    /** Stochastic ハンドルプール。 */
    StochasticHandlePool *stochasticHandlePool;

    /** ハンドル値。 */
    int handle;

    /** ロガー。 */
    Logger logger;

    /**
     * 市場コンテキストを使用して Stochastic の %K（main）値を取得する。
     *
     * @param fromMarketContext 対象の市場コンテキスト。
     * @param shift 参照シフト。
     * @param value 取得した %K 値（out）。
     * @return 取得できた場合 true。
     */
    bool getMain(MarketContext &fromMarketContext, int shift, double &value) {
        value = 0.0;

        if (!this.ensureInitialized(fromMarketContext)) {
            this.logger.error(__FUNCTION__, "failed to initialize stochastic handle in getMain");
            return false;
        }

        double buffer[];
        ArraySetAsSeries(buffer, true);
        ResetLastError();
        int copied = CopyBuffer(this.handle, 0, shift, 1, buffer);
        if (copied != 1) {
            this.logger.error(__FUNCTION__, StringFormat("CopyBuffer(main) error. code=%d", GetLastError()));
            return false;
        }

        if (!MathIsValidNumber(buffer[0]) || buffer[0] == EMPTY_VALUE) {
            this.logger.error(__FUNCTION__, "CopyBuffer(main) returned invalid value");
            return false;
        }

        value = buffer[0];

        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(
                __FUNCTION__,
                StringFormat(
                    "symbol=%s period=%d shift=%d main=%.5f",
                    fromMarketContext.symbolName,
                    fromMarketContext.timeFrame,
                    shift,
                    value
                )
            );
        }

        return true;
    }

    /**
     * 市場コンテキストを使用して Stochastic の %D（signal）値を取得する。
     *
     * @param fromMarketContext 対象の市場コンテキスト。
     * @param shift 参照シフト。
     * @param value 取得した %D 値（out）。
     * @return 取得できた場合 true。
     */
    bool getSignal(MarketContext &fromMarketContext, int shift, double &value) {
        value = 0.0;

        if (!this.ensureInitialized(fromMarketContext)) {
            this.logger.error(__FUNCTION__, "failed to initialize stochastic handle in getSignal");
            return false;
        }

        double buffer[];
        ArraySetAsSeries(buffer, true);
        ResetLastError();
        int copied = CopyBuffer(this.handle, 1, shift, 1, buffer);
        if (copied != 1) {
            this.logger.error(__FUNCTION__, StringFormat("CopyBuffer(signal) error. code=%d", GetLastError()));
            return false;
        }

        if (!MathIsValidNumber(buffer[0]) || buffer[0] == EMPTY_VALUE) {
            this.logger.error(__FUNCTION__, "CopyBuffer(signal) returned invalid value");
            return false;
        }

        value = buffer[0];

        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(
                __FUNCTION__,
                StringFormat(
                    "symbol=%s period=%d shift=%d signal=%.5f",
                    fromMarketContext.symbolName,
                    fromMarketContext.timeFrame,
                    shift,
                    value
                )
            );
        }

        return true;
    }

    /**
     * シンボル名と時間足で Stochastic ハンドルを初期化する。
     *
     * @param symbol 対象シンボル。
     * @param period 対象時間足。
     * @return 初期化できた場合 true。
     */
    bool ensureInitialized(string symbol, ENUM_TIMEFRAMES period) {
        MarketContext context(symbol, period);

        return this.ensureInitialized(context);
    }

    /**
     * 市場コンテキストを使用してハンドルを初期化する。
     *
     * @param fromMarketContext 初期化対象の市場コンテキスト。
     * @return 初期化できた場合は true。
     */
    bool ensureInitialized(MarketContext &fromMarketContext) {
        if (this.stochasticHandlePool == NULL) {
            this.logger.error(__FUNCTION__, "stochasticHandlePool is NULL");
            return false;
        }

        int pooledHandle = this.stochasticHandlePool.getHandle(fromMarketContext.timeFrame);
        if (pooledHandle == INVALID_HANDLE) {
            this.logger.error(__FUNCTION__, StringFormat("failed to get handle from pool. symbol=%s period=%d code=%d", fromMarketContext.symbolName, (int)fromMarketContext.timeFrame, GetLastError()));
            return false;
        }

        this.handle = pooledHandle;

        if (this.logger.isDebugOutputEnabled()) {
            this.logger.debug(__FUNCTION__, StringFormat("initialized from pool. symbol=%s period=%d handle=%d", fromMarketContext.symbolName, (int)fromMarketContext.timeFrame, this.handle));
        }

        return true;
    }

    /**
     * メインラインとシグナルラインの大小を比較する。
     *
     * @param main %K 値。
     * @param signal %D 値。
     * @return main - signal >= 0 の場合 true。
     */
    bool isPlus(double main, double signal) {
        bool debugOutputEnabled = this.logger.isDebugOutputEnabled();
        if (debugOutputEnabled) {
            this.logger.debug(__FUNCTION__, StringFormat("main=%.5f signal=%.5f", main, signal));
        }

        bool plus = ZigZagElliotAnalysisProfile::isStochasticBuyDirection(
            main,
            signal
        );

        if (debugOutputEnabled) {
            string plusText = "false";
            if (plus) {
                plusText = "true";
            }

            this.logger.debug(__FUNCTION__, StringFormat("plus=%s", plusText));
        }

        return plus;
    }
};

#endif // __STOCHASTIC_MQH__
