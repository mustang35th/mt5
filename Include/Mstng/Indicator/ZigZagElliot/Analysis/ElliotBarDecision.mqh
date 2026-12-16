//+------------------------------------------------------------------+
//|                                            ElliotBarDecision.mqh |
//|                                  Copyright 2026, MetaQuotes Ltd. |
//|                                             https://www.mql5.com |
//+------------------------------------------------------------------+

#ifndef MSTNG_ELLIOT_BAR_DECISION_MQH
#define MSTNG_ELLIOT_BAR_DECISION_MQH

#include <Mstng\Indicator\ZigZagElliot\Analysis\ElliotUpdateResult.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthGapRequirements.mqh>
#include <Mstng\Indicator\ZigZagElliot\Strength\CurrencyStrengthWaitState.mqh>
#include <Mstng\Strength\CurrencyStrengthExecutionInfo.mqh>

/**
 * 分析済みの足をアラート判定へ渡せるか、固定したM5枠の順位を待つかを判定する。
 * 描画完了と処理済み時刻の確定は呼び出し側で行う。
 */
class ElliotBarDecision {
public:
    /**
     * 通常チャートのM1は足交代と中短期順位を確認し、従来の増減待ちとは独立に判定する。
     * 方向不明や不一致は取得済みとして通常のアラート判定に渡す。
     */
    static ElliotUpdateResult resolve(const bool fromProcessed, const datetime fromStartBarTime,
            const datetime fromCurrentBarTime, const CurrencyStrengthExecutionInfo &fromExecutionInfo,
            const CurrencyStrengthGapRequirements &fromRequirements, CurrencyStrengthWaitState &fromWaitState,
            const bool fromLiveM1, const bool fromRequireRanks) {
        if (fromProcessed) {
            return updateNormal;
        }

        if (fromLiveM1) {
            ElliotUpdateResult result = resolveLiveM1(fromStartBarTime, fromCurrentBarTime, fromExecutionInfo,
                fromRequireRanks);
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
            const CurrencyStrengthExecutionInfo &fromExecutionInfo, const bool fromRequireRanks) {
        datetime now = TimeTradeServer();
        if (now <= 0) {
            now = TimeCurrent();
        }

        ElliotUpdateResult window = resolveM1Window(fromStartBarTime, fromCurrentBarTime, now);
        if (window != updateNewBar) {
            return window;
        }

        datetime targetM5 = CurrencyStrengthWaitState::getM5BarTime(fromCurrentBarTime);
        if (fromRequireRanks && !fromExecutionInfo.hasMediumShortRanksAt(targetM5)) {
            return updateRankDataWaiting;
        }

        return updateNewBar;
    }

    /**
     * 分析中の足交代と時刻の逆転を先に確認し、足の開始から60秒未満だけ順位確認へ進める。
     */
    static ElliotUpdateResult resolveM1Window(const datetime fromStartBarTime,
            const datetime fromCurrentBarTime, const datetime fromNow) {
        if (fromStartBarTime != fromCurrentBarTime || fromNow < fromCurrentBarTime) {
            return updateRankRefreshWaiting;
        }

        // 無配信時も同じ過去足の順位や補正を無期限に再試行しない。
        if (fromNow >= fromCurrentBarTime + 60) {
            return updateRankExpired;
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
