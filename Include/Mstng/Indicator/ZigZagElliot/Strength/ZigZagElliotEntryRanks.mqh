//+------------------------------------------------------------------+
//|                                       ZigZagElliotEntryRanks.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ZIG_ZAG_ELLIOT_ENTRY_RANKS_MQH
#define MSTNG_ZIG_ZAG_ELLIOT_ENTRY_RANKS_MQH

#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 通常版とMonitorの必要順位と方向判定。増減履歴の設定は呼出側で扱う。
 */
class ZigZagElliotEntryRanks {
public:
    /**
     * M1は中短期だけで判定できる。
     */
    static bool mediumShortOnly(const ENUM_TIMEFRAMES fromFrame) {
        return fromFrame == PERIOD_M1;
    }

    /**
     * 必要な順位と対象M5時刻の一致を確認する。H1の長中期限定も維持する。
     */
    static bool hasExact(const CurrencyStrengthExecutionInfo &fromInfo,
            const ENUM_TIMEFRAMES fromFrame, const bool fromLongMediumOnly = false) {
        if (mediumShortOnly(fromFrame)) {
            return fromInfo.isExactMediumShortM5Bar();
        }

        if (fromLongMediumOnly) {
            return fromInfo.isExactLongMediumM5Bar();
        }

        return fromInfo.isExactM5Bar();
    }

    /**
     * 必要順位の取得後にM1・M5の方向を判定する。同順位はどちらの方向にも該当しない。
     */
    static bool aligned(const CurrencyStrengthExecutionInfo &fromInfo,
            const ENUM_TIMEFRAMES fromFrame, const bool fromIsBuy) {
        if (mediumShortOnly(fromFrame)) {
            return fromInfo.isMediumShortDirectionAligned(fromIsBuy);
        }

        return fromInfo.isDirectionAligned(fromIsBuy);
    }
};

#endif // MSTNG_ZIG_ZAG_ELLIOT_ENTRY_RANKS_MQH
