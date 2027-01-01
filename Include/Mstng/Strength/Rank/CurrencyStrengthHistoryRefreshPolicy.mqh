//+------------------------------------------------------------------+
//|                         CurrencyStrengthHistoryRefreshPolicy.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_CURRENCY_STRENGTH_HISTORY_REFRESH_POLICY_MQH
#define MSTNG_CURRENCY_STRENGTH_HISTORY_REFRESH_POLICY_MQH

#include <Mstng\Common\M5BarInterval.mqh>

/**
 * 順位履歴の再取得時刻と未着時の待機時間を決める。
 */
class CurrencyStrengthHistoryRefreshPolicy {
public:
    /**
     * テスターは対象足の変化時だけ、通常時は指定間隔でも更新する。
     */
    static bool due(const datetime fromLast, const datetime fromTarget, const bool fromTester,
            const ulong fromTicks, const ulong fromInterval) {
        if (fromLast != fromTarget) {
            return true;
        }

        return !fromTester && GetTickCount64() - fromTicks >= fromInterval;
    }

    /**
     * 候補の順位差・継続率で履歴が不足した場合の再取得間隔を返す。
     */
    static ulong candidateRetryMilliseconds() { return 60000; }

    /**
     * 全通貨は未着時だけ再照会までの待機を最大5秒とする。
     */
    static ulong waitingInterval(const ulong fromNormal, const bool fromWaiting) {
        if (fromWaiting && fromNormal > 5000) {
            return 5000;
        }

        return fromNormal;
    }

    /**
     * 順位差は5秒から通常間隔まで段階的に延ばす。
     */
    static ulong interval(const ulong fromNormal, const bool fromAvailable,
            const bool fromReset, const ulong fromPrevious) {
        if (fromAvailable) {
            return fromNormal;
        }

        if (fromReset) {
            return 5000;
        }

        return MathMin(fromNormal, fromPrevious * 2);
    }

    /**
     * 同一接続で取得した有効な更新番号と検索区間が一致する場合だけ省略する。
     */
    static bool unchanged(const bool fromSameConnection, const long fromVersion, const long fromSavedVersion,
            const datetime fromStart, const datetime fromTarget,
            const datetime fromSavedStart, const datetime fromSavedTarget) {
        return fromSameConnection && fromVersion > 0 && fromVersion == fromSavedVersion
            && fromStart == fromSavedStart && fromTarget == fromSavedTarget;
    }

    /**
     * 前回の末尾より後の欠損を飛ばさず、必要な本数だけ遡る。
     */
    static datetime recheckStart(const datetime fromStart, const datetime fromTarget,
            const datetime fromLast, const int fromOverlap) {
        if (fromLast < fromStart || fromLast > fromTarget) {
            return fromStart;
        }

        datetime recent = fromTarget - fromOverlap * M5_BAR_SECONDS;
        if (recent < fromStart) {
            return fromStart;
        }

        if (fromLast < recent) {
            return fromLast;
        }

        return recent;
    }
};

#endif // MSTNG_CURRENCY_STRENGTH_HISTORY_REFRESH_POLICY_MQH
