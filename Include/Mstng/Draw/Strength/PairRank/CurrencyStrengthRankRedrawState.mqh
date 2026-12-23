//+------------------------------------------------------------------+
//|                              CurrencyStrengthRankRedrawState.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_REDRAW_STATE_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_REDRAW_STATE_MQH

#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 前面化で再描画するための直近の内容を保持する。更新要否の判定は表示元が担当する。
 */
class CurrencyStrengthRankRedrawState {
public:
    /** 直前の有効な順位を表示中の場合true。 */
    bool hasRankData;

    /** 再生成に使用する最新の実行時通貨強弱情報。描画失敗時も保持する。 */
    CurrencyStrengthExecutionInfo lastExecutionInfo;

    /** 再生成に使用する基軸通貨コード。 */
    string lastBaseCurrency;

    /** 再生成に使用する決済通貨コード。 */
    string lastQuoteCurrency;

    /** 再生成時に有効な順位を表示する場合true。 */
    bool lastDisplayAvailable;

    /** 再生成時に取得エラーを重ねる場合true。描画失敗時も保持する。 */
    bool lastDisplayError;

    /**
     * 順位が得られた場合の再描画内容を保存する。
     */
    void accept(const CurrencyStrengthExecutionInfo &fromInfo) {
        this.lastExecutionInfo = fromInfo;
        this.lastBaseCurrency = fromInfo.pairRankInfo.baseCurrency;
        this.lastQuoteCurrency = fromInfo.pairRankInfo.quoteCurrency;
        this.lastDisplayAvailable = true;
        this.lastDisplayError = false;
    }

    /**
     * 順位がない場合も通貨名だけは再表示できるようにする。
     */
    void unavailable(const string fromBaseCurrency, const string fromQuoteCurrency) {
        this.hasRankData = false;
        this.lastExecutionInfo.reset();
        this.lastBaseCurrency = fromBaseCurrency;
        this.lastQuoteCurrency = fromQuoteCurrency;
        this.lastDisplayAvailable = false;
        this.lastDisplayError = false;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_REDRAW_STATE_MQH
