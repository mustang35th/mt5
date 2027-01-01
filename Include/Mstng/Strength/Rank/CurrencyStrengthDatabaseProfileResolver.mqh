//+------------------------------------------------------------------+
//|                      CurrencyStrengthDatabaseProfileResolver.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_DATABASE_PROFILE_RESOLVER_MQH
#define MSTNG_CURRENCY_STRENGTH_DATABASE_PROFILE_RESOLVER_MQH

#include <Mstng\Strength\Rank\CurrencyStrengthRankDatabaseProfile.mqh>

/**
 * 順位の検索元を実行環境と指定プロファイルから決める。
 */
class CurrencyStrengthDatabaseProfileResolver {
public:
    /**
     * 自動選択と併用時の計算バージョンは実行環境に合わせる。
     */
    static bool usesTester(const CurrencyStrengthRankDatabaseProfile fromProfile, const bool fromRuntimeTester) {
        if (fromProfile == CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_TESTER) {
            return true;
        }

        if (fromProfile == CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE) {
            return false;
        }

        return fromRuntimeTester;
    }

    /**
     * LIVEを優先して欠損分だけテスターから取得するか判定する。
     */
    static bool prefersLive(const CurrencyStrengthRankDatabaseProfile fromProfile) {
        return fromProfile == CURRENCY_STRENGTH_RANK_DATABASE_PROFILE_LIVE_THEN_TESTER;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_DATABASE_PROFILE_RESOLVER_MQH
