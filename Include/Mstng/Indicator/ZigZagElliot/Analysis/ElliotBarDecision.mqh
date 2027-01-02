//+------------------------------------------------------------------+
//|                                            ElliotBarDecision.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_BAR_DECISION_MQH
#define MSTNG_ELLIOT_BAR_DECISION_MQH

#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotUpdateResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Schedule\ZigZagElliotUpdateInterval.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthGapRequirements.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthWaitState.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\ZigZagElliotEntryRanks.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 分析済みの足をアラート判定へ渡せるか、固定したM5枠の順位を待つかを判定する。
 * 描画完了と処理済み時刻の確定は呼び出し側で行う。
 */
class ElliotBarDecision {
public:
    /**
     * M1の検知・分析と期限判定に使うサーバー時刻。未取得時は直近の配信時刻を使う。
     */
    static datetime serverNow() {
        datetime now = TimeTradeServer();
        if (now <= 0) {
            now = TimeCurrent();
        }

        return now;
    }

    /**
     * 前倒し・分析完了時の判定・期限切れ診断で共通のM1期限を返す。
     */
    static datetime m1Deadline(const datetime fromBar) {
        return fromBar + 60;
    }

    /**
     * 通常タイマーの次の確認までに期限を跨ぎ得る場合だけ、初検出したM1足を前倒しする。
     */
    static bool wouldMissM1Deadline(const datetime fromBar, const ulong fromDelayMs) {
        // 予約時刻を過ぎていても、次のタイマーまでに判定期限を迎える場合がある。
        datetime now = serverNow();
        datetime deadline = m1Deadline(fromBar);
        if (now < fromBar || now >= deadline) {
            return false;
        }

        // 予約の残り時間にはタイマーの確認周期が含まれない。期限自体は延長しない。
        long remaining = deadline - now - ZZE_TIMER_SECONDS;

        return remaining <= 0 || fromDelayMs > (ulong)remaining * 1000;
    }

    /**
     * M1・M5は分析開始時と同じ足の開始以上、次足の開始未満だけ判定する。
     */
    static ElliotUpdateResult resolveWindow(const ENUM_TIMEFRAMES fromFrame, const datetime fromStartBarTime,
            const datetime fromCurrentBarTime, const datetime fromNow) {
        if (fromCurrentBarTime <= 0 || fromStartBarTime != fromCurrentBarTime || fromNow < fromCurrentBarTime) {
            return updateRankRefreshWaiting;
        }

        if (fromFrame == PERIOD_M1) {
            if (fromNow >= m1Deadline(fromCurrentBarTime)) {
                return updateRankExpired;
            }
        } else if (fromFrame == PERIOD_M5) {
            if (CurrencyStrengthWaitState::getM5BarTime(fromNow) != fromCurrentBarTime) {
                return updateRankExpired;
            }
        } else {
            return updateRankRefreshWaiting;
        }

        return updateNewBar;
    }

    /**
     * 通常チャートのM1・M5は足交代と必要な順位を確認し、従来の増減待ちとは独立に判定する。
     * 方向不明や不一致は取得済みとして通常のアラート判定に渡す。
     * @param fromM1DecisionTime 期限判定に実際に使った時刻。判定していない場合は0。
     */
    static ElliotUpdateResult resolve(const bool fromProcessed, const datetime fromStartBarTime,
            const datetime fromCurrentBarTime, const CurrencyStrengthExecutionInfo &fromExecutionInfo,
            const CurrencyStrengthGapRequirements &fromRequirements, CurrencyStrengthWaitState &fromWaitState,
            const bool fromLiveM1, const bool fromRequireRanks, datetime &fromM1DecisionTime,
            const bool fromLiveM5 = false) {
        fromM1DecisionTime = 0;
        if (fromProcessed) {
            return updateNormal;
        }

        if (fromLiveM1) {
            fromM1DecisionTime = serverNow();
            ElliotUpdateResult result = resolveLiveM1(fromStartBarTime, fromCurrentBarTime, fromExecutionInfo,
                fromRequireRanks, fromM1DecisionTime);
            if (result != updateNewBar) {
                return result;
            }
        } else if (fromLiveM5) {
            ElliotUpdateResult result = resolveLiveM5(fromStartBarTime, fromCurrentBarTime, fromExecutionInfo,
                fromRequireRanks, serverNow());
            if (result != updateNewBar) {
                return result;
            }
        }

        if (!fromRequirements.needsWait()) {
            return updateNewBar;
        }

        return resolveGapWait(fromStartBarTime, fromCurrentBarTime, fromExecutionInfo, fromRequirements, fromWaitState);
    }

private:
    /**
     * LIVEのM1だけ足交代・60秒の期限・対象M5の中短期順位を順番に確認する。
     * updateNewBarは次の順位差判定へ進めることを表す。
     */
    static ElliotUpdateResult resolveLiveM1(const datetime fromStartBarTime, const datetime fromCurrentBarTime,
            const CurrencyStrengthExecutionInfo &fromExecutionInfo, const bool fromRequireRanks,
            const datetime fromNow) {
        ElliotUpdateResult window = resolveWindow(PERIOD_M1, fromStartBarTime, fromCurrentBarTime, fromNow);
        if (window != updateNewBar) {
            return window;
        }

        datetime targetM5 = CurrencyStrengthWaitState::getM5BarTime(fromCurrentBarTime);
        if (fromRequireRanks && !ZigZagElliotEntryRanks::hasRanksAt(fromExecutionInfo, PERIOD_M1, targetM5)) {
            return updateRankDataWaiting;
        }

        return updateNewBar;
    }

    /**
     * 通常版M5は対象足の終了まで両期間の順位を待つ。足交代時は旧足を通知しない。
     */
    static ElliotUpdateResult resolveLiveM5(const datetime fromStartBarTime, const datetime fromCurrentBarTime,
            const CurrencyStrengthExecutionInfo &fromExecutionInfo, const bool fromRequireRanks,
            const datetime fromNow) {
        ElliotUpdateResult window = resolveWindow(PERIOD_M5, fromStartBarTime, fromCurrentBarTime, fromNow);
        if (window != updateNewBar) {
            return window;
        }

        if (fromRequireRanks && !ZigZagElliotEntryRanks::hasRanksAt(fromExecutionInfo, PERIOD_M5, fromCurrentBarTime)) {
            return updateRankDataWaiting;
        }

        return updateNewBar;
    }

    /**
     * 順位差の確認が必要な場合だけ評価時刻のM5枠と待機状態を照合する。
     */
    static ElliotUpdateResult resolveGapWait(const datetime fromStartBarTime, const datetime fromCurrentBarTime,
            const CurrencyStrengthExecutionInfo &fromExecutionInfo, const CurrencyStrengthGapRequirements &fromRequirements,
            CurrencyStrengthWaitState &fromWaitState) {
        datetime evaluationTime = TimeCurrent();
        if (evaluationTime <= 0) {
            evaluationTime = fromCurrentBarTime;
        }

        datetime evaluationM5Time = CurrencyStrengthWaitState::getM5BarTime(evaluationTime);
        if (fromStartBarTime != fromCurrentBarTime
                || (fromExecutionInfo.targetM5BarTime > 0
                    && fromExecutionInfo.targetM5BarTime != evaluationM5Time)) {
            return updateRankRefreshWaiting;
        }

        ENUM_CURRENCY_STRENGTH_WAIT_RESULT waitResult = fromWaitState.evaluate(
            fromCurrentBarTime, evaluationM5Time, fromExecutionInfo,
            fromRequirements.longMediumEnabled, fromRequirements.mediumShortEnabled);
        if (waitResult == CURRENCY_STRENGTH_WAIT_READY) {
            return updateNewBar;
        }
        if (waitResult == CURRENCY_STRENGTH_WAIT_EXPIRED) {
            return updateRankExpired;
        }

        return updateRankDataWaiting;
    }
};

#endif // MSTNG_ELLIOT_BAR_DECISION_MQH
