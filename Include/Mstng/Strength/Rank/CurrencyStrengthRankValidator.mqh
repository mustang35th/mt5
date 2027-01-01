//+------------------------------------------------------------------+
//|                                CurrencyStrengthRankValidator.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_RANK_VALIDATOR_MQH
#define MSTNG_CURRENCY_STRENGTH_RANK_VALIDATOR_MQH

/**
 * 通貨強弱の順位と表示バッファの有効範囲を判定する。
 */
class CurrencyStrengthRankValidator {
public:
    /**
     * 主要8通貨の順位か判定する。
     */
    static bool isValidRank(const int fromRank) {
        return fromRank >= 1 && fromRank <= 8;
    }

    /**
     * 基軸通貨と決済通貨の順位がともに有効か判定する。同順位も有効値とする。
     */
    static bool isValidPair(const int fromBaseRank, const int fromQuoteRank) {
        return isValidRank(fromBaseRank) && isValidRank(fromQuoteRank);
    }

    /**
     * 未設定値を除き、小数のまま表示範囲を判定する。
     */
    static bool isActualRankBufferValue(const double fromValue) {
        return fromValue != EMPTY_VALUE && fromValue >= 1.0 && fromValue <= 8.0;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_RANK_VALIDATOR_MQH
