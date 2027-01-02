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
     * 比較ログと監視欄の順位差を期間別に取得する。欠損した他方の期間に依存しない。
     */
    static bool tryDifference(const CurrencyStrengthPairRankInfo &fromPair, const bool fromLongMedium,
            int &toDifference) {
        int baseRank = fromPair.baseMediumShortTermAverageRank;
        int quoteRank = fromPair.quoteMediumShortTermAverageRank;
        if (fromLongMedium) {
            baseRank = fromPair.baseLongMediumTermAverageRank;
            quoteRank = fromPair.quoteLongMediumTermAverageRank;
        }

        toDifference = 0;
        if (!CurrencyStrengthRankValidator::isValidPair(baseRank, quoteRank)) {
            return false;
        }

        toDifference = CurrencyStrengthRankDeltaEvaluator::calculateGap(baseRank, quoteRank);

        return true;
    }

    /**
     * 未取得と同順位を区別する。取得レコードの時刻はログのrankM5に併記する。
     */
    static string differenceText(const CurrencyStrengthExecutionInfo &fromInfo, const bool fromLongMedium) {
        int difference = 0;
        if (fromInfo.status != CURRENCY_STRENGTH_EXECUTION_STATUS_FOUND
                || !tryDifference(fromInfo.pairRankInfo, fromLongMedium, difference)) {
            return "NA";
        }

        return IntegerToString(difference);
    }

    /**
     * M1は中短期だけで判定できる。
     */
    static bool mediumShortOnly(const ENUM_TIMEFRAMES fromFrame) {
        return fromFrame == PERIOD_M1;
    }

    /**
     * 通常版と統合EAではH1だけ長中期の順位に限定する。
     */
    static bool longMediumOnly(const ENUM_TIMEFRAMES fromFrame) {
        return fromFrame == PERIOD_H1;
    }

    /**
     * M5は両期間の順位が揃うまで未完了データを再取得する。
     */
    static bool retryIncomplete(const ENUM_TIMEFRAMES fromFrame) {
        return fromFrame == PERIOD_M5;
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
     * 分析した足に対応するM5の順位だけを判定に使う。表示用の直近順位は許可しない。
     */
    static bool hasRanksAt(const CurrencyStrengthExecutionInfo &fromInfo, const ENUM_TIMEFRAMES fromFrame,
            const datetime fromTargetM5BarTime, const bool fromLongMediumOnly = false) {
        return fromTargetM5BarTime > 0 && fromInfo.targetM5BarTime == fromTargetM5BarTime
            && hasExact(fromInfo, fromFrame, fromLongMediumOnly);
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
