//+------------------------------------------------------------------+
//|                                               GmmaHandlePool.mqh |
//|                                  Copyright 2025, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+
#property copyright "Copyright 2025, MetaQuotes Ltd."
#property link      "https://www.mql5.com"
#property strict

#ifndef MSTNG_GMMA_HANDLE_POOL_MQH
#define MSTNG_GMMA_HANDLE_POOL_MQH

#include <Mstng\Common\MarketContext.mqh>
#include <Mstng\Oscillator\GmmaConfirmedBarCache.mqh>
#include <Mstng\Oscillator\HandlePoolBase.mqh>

/**
 * GMMA（本実装では EMA30 / EMA60）のハンドルを時間足ごとに管理するクラス（固定8時間足）。
 *
 * 対象時間足:
 * - MN1, W1, D1, H4, H1, M15, M5, M1
 *
 * 管理対象:
 * - iMA(..., 30, MODE_EMA, PRICE_CLOSE)
 * - iMA(..., 60, MODE_EMA, PRICE_CLOSE)
 *
 * - setTimeframesFromMn1To(fromSymbolName, lastTimeFrame): MN1 から指定時間足まで生成
 * - getEma30Handle(timeFrame) / getEma60Handle(timeFrame): ハンドル取得（未生成なら生成）
 * - setParameters(...): パラメータ変更（必要時に全解放）
 * - releaseAll(): 全解放
 */
class GmmaHandlePool : public HandlePoolBase {


public:
    /**
     * 空のコンストラクタ（デフォルト設定）
     *
     * 初期値:
     * - ema30Period   = 30
     * - ema60Period   = 60
     * - maMethod      = MODE_EMA
     * - appliedPrice  = PRICE_CLOSE
     *
     * symbolName はカレントシンボル（Symbol()）を設定する。
     */
    GmmaHandlePool() {
        this.initialize(Symbol(), 30, 60, MODE_EMA, PRICE_CLOSE, 0);
    }

    /**
     * コンストラクタ
     *
     * @param fromSymbolName   対象シンボル。
     * @param fromEma30Period  EMA30 の期間。
     * @param fromEma60Period  EMA60 の期間。
     * @param fromMaMethod     MA種別（通常 MODE_EMA）。
     * @param fromAppliedPrice 適用価格。
     * @param fromMaShift      移動平均の表示shift。
     */
    GmmaHandlePool(string fromSymbolName,
                   int fromEma30Period,
                   int fromEma60Period,
                   ENUM_MA_METHOD fromMaMethod,
                   ENUM_APPLIED_PRICE fromAppliedPrice,
                   int fromMaShift = 0) {
        this.initialize(
            fromSymbolName,
            fromEma30Period,
            fromEma60Period,
            fromMaMethod,
            fromAppliedPrice,
            fromMaShift
        );
    }

    /**
     * MarketContextを使用して初期化する。
     *
     * @param fromMarketContext 対象の市場コンテキスト。
     * @param fromEma30Period EMA30の期間。
     * @param fromEma60Period EMA60の期間。
     * @param fromMaMethod MA種別。
     * @param fromAppliedPrice 適用価格。
     * @param fromMaShift 移動平均の表示shift。
     */
    GmmaHandlePool(
        MarketContext &fromMarketContext,
        int fromEma30Period,
        int fromEma60Period,
        ENUM_MA_METHOD fromMaMethod,
        ENUM_APPLIED_PRICE fromAppliedPrice,
        int fromMaShift = 0
    ) {
        this.initialize(
            fromMarketContext,
            fromEma30Period,
            fromEma60Period,
            fromMaMethod,
            fromAppliedPrice,
            fromMaShift
        );
    }

    /**
     * デストラクタ（念のため解放）
     */
    ~GmmaHandlePool() {
        this.releaseAll();
    }

    /**
     * ハンドル生成対象の市場コンテキストを設定する。
     *
     * @param fromMarketContext ハンドル生成対象の市場コンテキスト。
     */
    void setMarketContext(MarketContext &fromMarketContext) {
        this.ensureMarketContext(fromMarketContext);
    }

    /**
     * MN1 から指定時間足までのハンドルを生成する。
     *
     * @param fromSymbolName 対象シンボル（変更時は全ハンドルを解放して再作成する）。
     * @param lastTimeFrame  生成対象の終端時間足（固定8時間足のみ対応）。
     */
    void setTimeframesFromMn1To(string fromSymbolName, ENUM_TIMEFRAMES lastTimeFrame) {
        MarketContext context(fromSymbolName, lastTimeFrame);

        this.setTimeframesFromMn1To(context);
    }

    /**
     * 市場コンテキストを使用してMN1から指定時間足までのハンドルを生成する。
     *
     * @param fromMarketContext ハンドル生成範囲の基準となる市場コンテキスト。
     */
    void setTimeframesFromMn1To(MarketContext &fromMarketContext) {
        HandlePoolBase::setTimeframesFromMn1To(fromMarketContext);
    }

    /**
     * D1 から指定時間足までのハンドルを生成する。
     *
     * 例:
     * - lastTimeFrame=PERIOD_H1 -> D1, H4, H1
     * - lastTimeFrame=PERIOD_M1 -> D1, H4, H1, M15, M5, M1
     *
     * @param fromSymbolName 対象シンボル（変更時は全ハンドルを解放して再作成する）。
     * @param lastTimeFrame  生成対象の終端時間足（D1以下、固定8時間足のみ対応）。
     */
    void setTimeframesFromD1To(string fromSymbolName, ENUM_TIMEFRAMES lastTimeFrame) {
        MarketContext context(fromSymbolName, lastTimeFrame);

        this.setTimeframesFromD1To(context);
    }

    /**
     * 市場コンテキストを使用してD1から指定時間足までのハンドルを生成する。
     *
     * @param fromMarketContext ハンドル生成範囲の基準となる市場コンテキスト。
     */
    void setTimeframesFromD1To(MarketContext &fromMarketContext) {
        HandlePoolBase::setTimeframesFromD1To(fromMarketContext);
    }

    /**
     * パラメータを設定する。
     *
     * 既存ハンドルは「パラメータが変わった場合のみ」全解放する。
     *
     * @param fromEma30Period EMA30の期間。
     * @param fromEma60Period EMA60の期間。
     * @param fromMaMethod MA種別。
     * @param fromAppliedPrice 適用価格。
     * @param fromMaShift 移動平均の表示shift。
     */
    void setParameters(
        int fromEma30Period,
        int fromEma60Period,
        ENUM_MA_METHOD fromMaMethod,
        ENUM_APPLIED_PRICE fromAppliedPrice,
        int fromMaShift = 0
    ) {
        bool needReset = false;

        if (this.ema30Period != fromEma30Period) {
            needReset = true;
        }

        if (this.ema60Period != fromEma60Period) {
            needReset = true;
        }

        if (this.maMethod != fromMaMethod) {
            needReset = true;
        }

        if (this.appliedPrice != fromAppliedPrice) {
            needReset = true;
        }

        if (this.maShift != fromMaShift) {
            needReset = true;
        }

        if (!needReset) {

            return;
        }

        this.releaseAll();

        this.ema30Period = fromEma30Period;
        this.ema60Period = fromEma60Period;
        this.maMethod = fromMaMethod;
        this.appliedPrice = fromAppliedPrice;
        this.maShift = fromMaShift;
    }

    /**
     * EMA30 ハンドルを取得する（未生成なら生成）。
     */
    int getEma30Handle(ENUM_TIMEFRAMES timeFrame) {
        int index = this.findIndex(timeFrame);

        if (index < 0) {
            Print("Unsupported timeframe: ", EnumToString(timeFrame));

            return INVALID_HANDLE;
        }

        this.createIfNeeded(index);

        return this.ema30Handles[index];
    }

    /**
     * EMA60 ハンドルを取得する（未生成なら生成）。
     */
    int getEma60Handle(ENUM_TIMEFRAMES timeFrame) {
        int index = this.findIndex(timeFrame);

        if (index < 0) {
            Print("Unsupported timeframe: ", EnumToString(timeFrame));

            return INVALID_HANDLE;
        }

        this.createIfNeeded(index);

        return this.ema60Handles[index];
    }

    /**
     * 共有プールが所有するM5確定足の結果キャッシュを取得する。
     */
    GmmaConfirmedBarCache *getConfirmedM5Cache() {
        return GetPointer(this.confirmedM5Cache);
    }

    /**
     * 全ハンドルと確定足の保存結果を解放する。
     */
    void releaseAll() {
        this.confirmedM5Cache.invalidate();
        for (int i = 0; i < TIMEFRAME_SIZE; i++) {
            this.releaseHandle(this.ema30Handles[i]);
            this.releaseHandle(this.ema60Handles[i]);
        }
    }

protected:
    /**
     * 指定インデックスのEMAハンドルを未生成時のみ生成する。
     *
     * @param index 時間足インデックス。
     */
    virtual void createIfNeeded(int index) {
        if (index < 0 || index >= TIMEFRAME_SIZE) {

            return;
        }

        if (this.ema30Handles[index] != INVALID_HANDLE && this.ema60Handles[index] != INVALID_HANDLE) {

            return;
        }

        ENUM_TIMEFRAMES timeFrame = this.timeframes[index];
        if (timeFrame == PERIOD_M5) {
            this.confirmedM5Cache.invalidate();
        }

        int createdEma30Handle = iMA(
            this.marketContext.symbolName,
            timeFrame,
            this.ema30Period,
            this.maShift,
            this.maMethod,
            this.appliedPrice
        );
        int createdEma60Handle = iMA(
            this.marketContext.symbolName,
            timeFrame,
            this.ema60Period,
            this.maShift,
            this.maMethod,
            this.appliedPrice
        );

        if (createdEma30Handle == INVALID_HANDLE || createdEma60Handle == INVALID_HANDLE) {
            this.releaseHandle(createdEma30Handle);
            this.releaseHandle(createdEma60Handle);

            Print("iMA failed. timeframe=", EnumToString(timeFrame), " err=", GetLastError());

            return;
        }

        this.ema30Handles[index] = createdEma30Handle;
        this.ema60Handles[index] = createdEma60Handle;
    }

    /**
     * インジケーターハンドルを解放する（INVALID_HANDLE の場合は何もしない）。
     *
     * @param fromHandle 対象ハンドル（解放後 INVALID_HANDLE）。
     */
    void releaseHandle(int &fromHandle) {
        if (fromHandle == INVALID_HANDLE) {

            return;
        }

        IndicatorRelease(fromHandle);
        fromHandle = INVALID_HANDLE;
    }
    
private:
    /** M5確定足のGMMA結果。ハンドルと同じ寿命で保持する。 */
    GmmaConfirmedBarCache confirmedM5Cache;

    /** 30期間EMA周期。 */
    int ema30Period;

    /** 60期間EMA周期。 */
    int ema60Period;

    /** MA 計算方法。 */
    ENUM_MA_METHOD maMethod;

    /** 価格種別。 */
    ENUM_APPLIED_PRICE appliedPrice;

    /** 移動平均の表示shift。 */
    int maShift;

    /** 低速EMAの時間足別ハンドル配列。 */
    int ema30Handles[TIMEFRAME_SIZE];

    /** 高速EMAの時間足別ハンドル配列。 */
    int ema60Handles[TIMEFRAME_SIZE];
    
    /**
     * 指定シンボル・パラメータでGMMAハンドルを初期化する。
     *
     * @param fromSymbolName 対象シンボル。
     * @param fromEma30Period 30期間EMA。
     * @param fromEma60Period 60期間EMA。
     * @param fromMaMethod MA計算方法。
     * @param fromAppliedPrice 価格種別。
     * @param fromMaShift 移動平均の表示shift。
     */
    void initialize(string fromSymbolName,
                    int fromEma30Period,
                    int fromEma60Period,
                    ENUM_MA_METHOD fromMaMethod,
                    ENUM_APPLIED_PRICE fromAppliedPrice,
                    int fromMaShift) {
        MarketContext context(fromSymbolName, PERIOD_CURRENT);

        this.initialize(
            context,
            fromEma30Period,
            fromEma60Period,
            fromMaMethod,
            fromAppliedPrice,
            fromMaShift
        );
    }

    /**
     * MarketContextを使用して初期化する。
     *
     * @param fromMarketContext 対象の市場コンテキスト。
     * @param fromEma30Period EMA30の期間。
     * @param fromEma60Period EMA60の期間。
     * @param fromMaMethod MA種別。
     * @param fromAppliedPrice 適用価格。
     * @param fromMaShift 移動平均の表示shift。
     */
    void initialize(
        MarketContext &fromMarketContext,
        int fromEma30Period,
        int fromEma60Period,
        ENUM_MA_METHOD fromMaMethod,
        ENUM_APPLIED_PRICE fromAppliedPrice,
        int fromMaShift
    ) {
        this.initializeBase(fromMarketContext);

        this.ema30Period = fromEma30Period;
        this.ema60Period = fromEma60Period;
        this.maMethod = fromMaMethod;
        this.appliedPrice = fromAppliedPrice;
        this.maShift = fromMaShift;

        this.timeframes[0] = PERIOD_MN1;
        this.timeframes[1] = PERIOD_W1;
        this.timeframes[2] = PERIOD_D1;
        this.timeframes[3] = PERIOD_H4;
        this.timeframes[4] = PERIOD_H1;
        this.timeframes[5] = PERIOD_M15;
        this.timeframes[6] = PERIOD_M5;
        this.timeframes[7] = PERIOD_M1;

        for (int i = 0; i < TIMEFRAME_SIZE; i++) {
            this.ema30Handles[i] = INVALID_HANDLE;
            this.ema60Handles[i] = INVALID_HANDLE;
        }
    }

    /**
     * 時間足配列から指定時間足のインデックスを取得する。
     *
     * @param timeFrame 検索対象時間足。
     * @return インデックス（未発見は -1）。
     */
    int findIndex(ENUM_TIMEFRAMES timeFrame) {
        for (int i = 0; i < TIMEFRAME_SIZE; i++) {
            if (this.timeframes[i] == timeFrame) {

                return i;
            }
        }

        return -1;
    }

};

#endif // MSTNG_GMMA_HANDLE_POOL_MQH
